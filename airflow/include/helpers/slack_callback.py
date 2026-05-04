"""
Slack callbacks pour les DAGs Airflow.

Pattern : `on_failure_callback` enrichi avec :
- Task name + DAG name + Try number
- Last 10 lines des logs
- Lineage info (upstream/downstream)
- Lien direct vers la task dans Airflow UI
- Mention l'on-call si applicable

Usage :
    from include.helpers.slack_callback import notify_failure_callback

    @dag(
        on_failure_callback=notify_failure_callback,
        ...
    )
"""

from __future__ import annotations

import logging
import os
from typing import Any

import requests

logger = logging.getLogger(__name__)


def notify_failure_callback(context: dict[str, Any]) -> None:
    """
    Callback Airflow en cas de failure d'une task.

    Args:
        context: Airflow context dict (auto-fourni par Airflow)
    """
    try:
        webhook_url = os.environ.get("SLACK_WEBHOOK_URL")
        if not webhook_url:
            try:
                from airflow.models import Variable
                webhook_url = Variable.get("slack_webhook_url", default_var=None)
            except Exception:  # noqa: BLE001
                webhook_url = None

        if not webhook_url:
            logger.warning("Slack webhook not configured, skipping alert")
            return

        task_instance = context.get("task_instance")
        dag_run = context.get("dag_run")
        exception = context.get("exception")

        if not task_instance:
            logger.error("No task_instance in context, can't send Slack alert")
            return

        dag_id = task_instance.dag_id
        task_id = task_instance.task_id
        try_number = task_instance.try_number
        max_tries = task_instance.max_tries
        execution_date = (
            dag_run.logical_date.isoformat()
            if dag_run and dag_run.logical_date
            else "unknown"
        )

        # Lien direct vers la task dans Airflow UI
        airflow_base_url = os.environ.get(
            "AIRFLOW__WEBSERVER__BASE_URL",
            "https://cloud.astronomer.io",
        )
        task_url = (
            f"{airflow_base_url}/dags/{dag_id}/grid?"
            f"task_id={task_id}&execution_date={execution_date}"
        )

        # Last log lines (best effort, peut échouer)
        log_excerpt = _get_log_excerpt(task_instance)

        # Tag based mention : si DAG est tagged "critical", mentionne on-call
        mention = ""
        try:
            dag = context.get("dag")
            if dag and "critical" in (dag.tags or []):
                mention = "<!channel> "
        except Exception:  # noqa: BLE001
            pass

        # Construct Slack payload
        payload = {
            "text": f"❌ Airflow task failed: {dag_id}.{task_id}",
            "blocks": [
                {
                    "type": "header",
                    "text": {
                        "type": "plain_text",
                        "text": "❌ Airflow Task Failed",
                    },
                },
                {
                    "type": "section",
                    "fields": [
                        {"type": "mrkdwn", "text": f"*DAG:*\n`{dag_id}`"},
                        {"type": "mrkdwn", "text": f"*Task:*\n`{task_id}`"},
                        {"type": "mrkdwn", "text": f"*Try:*\n{try_number}/{max_tries}"},
                        {"type": "mrkdwn", "text": f"*Date:*\n{execution_date[:19]}"},
                    ],
                },
                {
                    "type": "section",
                    "text": {
                        "type": "mrkdwn",
                        "text": f"*Error:*\n```{str(exception)[:500] if exception else 'Unknown'}```",
                    },
                },
                {
                    "type": "section",
                    "text": {
                        "type": "mrkdwn",
                        "text": f"*Last log lines:*\n```{log_excerpt}```",
                    },
                },
                {
                    "type": "actions",
                    "elements": [
                        {
                            "type": "button",
                            "text": {"type": "plain_text", "text": "🔍 View in Airflow"},
                            "url": task_url,
                            "style": "primary",
                        },
                    ],
                },
            ],
        }

        if mention:
            payload["text"] = mention + payload["text"]

        response = requests.post(webhook_url, json=payload, timeout=10)
        response.raise_for_status()
        logger.info("Slack failure alert sent for %s.%s", dag_id, task_id)

    except Exception as exc:  # noqa: BLE001
        # NEVER raise dans un callback : ça pourrait masquer l'erreur originale
        logger.exception("Failed to send Slack alert: %s", exc)


def notify_success_callback(context: dict[str, Any]) -> None:
    """
    Callback en cas de success — utilisé seulement pour les DAGs critiques.

    Permet de signaler "tout va bien" sur des pipelines où le silence
    pourrait être interprété comme un problème (ex: rapports CFO).
    """
    try:
        webhook_url = os.environ.get("SLACK_WEBHOOK_URL")
        if not webhook_url:
            return

        task_instance = context.get("task_instance")
        if not task_instance:
            return

        dag_id = task_instance.dag_id
        execution_date = (
            context.get("dag_run").logical_date.isoformat()
            if context.get("dag_run")
            else "unknown"
        )

        payload = {
            "text": f"✅ {dag_id} completed successfully ({execution_date[:10]})",
        }

        requests.post(webhook_url, json=payload, timeout=10)
    except Exception as exc:  # noqa: BLE001
        logger.exception("Failed to send Slack success alert: %s", exc)


def notify_sla_miss_callback(
    dag,
    task_list,
    blocking_task_list,
    slas,
    blocking_tis,
) -> None:
    """SLA miss callback : alerte si une task dépasse son SLA."""
    try:
        webhook_url = os.environ.get("SLACK_WEBHOOK_URL")
        if not webhook_url:
            return

        task_names = ", ".join(t.task_id for t in task_list[:5])
        payload = {
            "text": f"⏰ SLA miss in DAG `{dag.dag_id}`",
            "blocks": [
                {
                    "type": "section",
                    "text": {
                        "type": "mrkdwn",
                        "text": (
                            f"⏰ *SLA Miss in `{dag.dag_id}`*\n"
                            f"Tasks: `{task_names}`\n"
                            f"Total slas: {len(slas)}"
                        ),
                    },
                },
            ],
        }
        requests.post(webhook_url, json=payload, timeout=10)
    except Exception as exc:  # noqa: BLE001
        logger.exception("Failed to send SLA miss alert: %s", exc)


def _get_log_excerpt(task_instance, max_lines: int = 10) -> str:
    """
    Extract les dernières lignes du log de la task (best effort).

    Note : selon le log handler configuré, ça peut être pas trivial à récupérer
    en runtime. Pour l'instant on retourne un placeholder. Phase 8.5 : intégrer
    un log retrieval natif.
    """
    return (
        f"(Last {max_lines} lines unavailable in callback context.\n"
        f"Click 'View in Airflow' button above for full logs.)"
    )
