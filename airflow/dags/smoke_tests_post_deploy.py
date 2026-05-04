"""
=============================================================================
DAG : smoke_tests_post_deploy
=============================================================================
Smoke tests qui valident que le pipeline produit de la donnée saine après
un deploy.

Pattern :
- Triggered automatiquement après dbt_transform success (via Datasets)
- 4 tests critiques, runs en parallèle
- Si 2+ tests fail → trigger le rollback workflow GitHub Actions

Best practice 2026 (sources : Harness, Vouch Engineering) :
- Smoke tests = focused, rapide (< 5 min total)
- PAS une regression suite. Juste les critical paths.
- Confidence threshold : 1 test fail = warning, 2+ = auto-rollback
=============================================================================
"""

from __future__ import annotations

import logging
import os
from datetime import timedelta
from pathlib import Path

import pendulum
import requests
from airflow.datasets import Dataset
from airflow.decorators import dag, task
from airflow.exceptions import AirflowFailException
from airflow.models import Variable

from include.helpers.slack_callback import notify_failure_callback
from include.helpers.snowflake_helpers import (
    get_database_for_target,
    get_snowflake_connection_kwargs,
    get_warehouse_for_workload,
)

logger = logging.getLogger(__name__)

# =============================================================================
# Datasets : on réagit aux marts mis à jour par dbt_transform
# =============================================================================
# Ces datasets sont émis par Cosmos automatiquement (emit_datasets=True)
# quand chaque mart est rebuilt.
# =============================================================================

MART_DATASETS = [
    Dataset(f"snowflake://MCS_DWH/MRT/{mart}")
    for mart in ["fct_orders", "fct_payments", "dim_users", "dim_companies"]
]

# =============================================================================
# Smoke test SQL files
# =============================================================================
SQL_DIR = Path("/usr/local/airflow/include/sql/smoke_tests")

SMOKE_TESTS = [
    {
        "name": "freshness_check",
        "file": "01_freshness_check.sql",
        "critical": True,  # Build-breaking : si fail → rollback
    },
    {
        "name": "row_count_drift",
        "file": "02_row_count_drift.sql",
        "critical": False,  # Non-build-breaking : alerte seulement
    },
    {
        "name": "financial_reconciliation",
        "file": "03_financial_reconciliation.sql",
        "critical": True,
    },
    {
        "name": "scd2_integrity",
        "file": "04_scd2_integrity.sql",
        "critical": True,
    },
]


# =============================================================================
# DAG
# =============================================================================
default_args = {
    "owner": "data-engineering",
    "depends_on_past": False,
    "retries": 1,  # Smoke tests : on retry une fois max, sinon c'est suspect
    "retry_delay": timedelta(minutes=2),
    "email_on_failure": False,
    "on_failure_callback": notify_failure_callback,
}


@dag(
    dag_id="smoke_tests_post_deploy",
    description=(
        "Smoke tests post-deploy : freshness, row count drift, "
        "financial reconciliation, SCD2 integrity. "
        "Trigger rollback si 2+ tests critical échouent."
    ),
    schedule=MART_DATASETS,  # Data-aware : trigger après dbt_transform success
    start_date=pendulum.datetime(2026, 1, 1, tz="America/Montreal"),
    catchup=False,
    default_args=default_args,
    tags=["mcs", "smoke-tests", "validation", "critical"],
    doc_md=__doc__,
    max_active_runs=1,
    dagrun_timeout=timedelta(minutes=15),
)
def smoke_tests_post_deploy():
    """Smoke tests post-deploy pour valider la sanity du pipeline."""

    @task(task_id="run_smoke_test")
    def run_smoke_test(test_config: dict) -> dict:
        """
        Run un smoke test SQL et retourne son status.

        Args:
            test_config: dict avec name, file, critical

        Returns:
            dict avec test_name, status (PASS/FAIL_*), critical, details
        """
        import snowflake.connector

        sql_path = SQL_DIR / test_config["file"]
        if not sql_path.exists():
            raise FileNotFoundError(f"SQL file not found: {sql_path}")

        sql_template = sql_path.read_text()
        database = get_database_for_target()

        # Replace template variable
        sql = sql_template.replace("{{ database }}", database)

        warehouse = get_warehouse_for_workload("dbt")
        conn_kwargs = get_snowflake_connection_kwargs(
            role="MCS_AIRFLOW_OPERATOR",
            warehouse=warehouse,
            database=database,
        )

        logger.info(
            "Running smoke test : %s (critical=%s)",
            test_config["name"],
            test_config["critical"],
        )

        with snowflake.connector.connect(**conn_kwargs) as conn:
            with conn.cursor() as cursor:
                cursor.execute(sql)
                columns = [desc[0] for desc in cursor.description]
                rows = cursor.fetchall()

        # Convertit les rows en dicts pour la lisibilité
        results = [dict(zip(columns, row)) for row in rows]

        # Détermine le status global du test (le pire des sub-status)
        has_fail = any(
            str(r.get("SMOKE_TEST_STATUS", "")).startswith("FAIL")
            for r in results
        )

        status = "FAIL" if has_fail else "PASS"

        outcome = {
            "test_name": test_config["name"],
            "status": status,
            "critical": test_config["critical"],
            "results": results,
        }

        if status == "FAIL":
            logger.error(
                "❌ Smoke test FAILED : %s\nResults: %s",
                test_config["name"],
                results,
            )
        else:
            logger.info("✅ Smoke test PASSED : %s", test_config["name"])

        return outcome

    @task(task_id="evaluate_results", trigger_rule="all_done")
    def evaluate_results(test_results: list[dict]) -> dict:
        """
        Évalue les résultats agrégés et décide du verdict global.

        Logique :
        - 0 fail        → success
        - 1 fail (any)  → warning (Slack alert mais pas de rollback)
        - 2+ critical fails → rollback automatique
        """
        critical_fails = [
            r for r in test_results
            if r["status"] == "FAIL" and r["critical"]
        ]
        warning_fails = [
            r for r in test_results
            if r["status"] == "FAIL" and not r["critical"]
        ]

        verdict = {
            "total_tests": len(test_results),
            "passed": sum(1 for r in test_results if r["status"] == "PASS"),
            "critical_fails": len(critical_fails),
            "warning_fails": len(warning_fails),
            "critical_fail_names": [r["test_name"] for r in critical_fails],
            "warning_fail_names": [r["test_name"] for r in warning_fails],
        }

        logger.info("Smoke tests verdict : %s", verdict)

        # Trigger rollback si 2+ critical fails
        if len(critical_fails) >= 2:
            verdict["action"] = "TRIGGER_ROLLBACK"
            logger.error(
                "🚨 %d critical smoke tests failed → triggering rollback",
                len(critical_fails),
            )
            _trigger_rollback_workflow(verdict)
            _trigger_pagerduty_incident(verdict)
            raise AirflowFailException(
                f"Smoke tests failed : {verdict['critical_fail_names']}"
            )
        elif critical_fails:
            verdict["action"] = "ALERT_ONLY"
            logger.warning(
                "⚠️ 1 critical smoke test failed → Slack alert (pas de rollback)",
            )
            _send_slack_alert(verdict)
        elif warning_fails:
            verdict["action"] = "WARNING"
            _send_slack_alert(verdict)
        else:
            verdict["action"] = "ALL_PASS"
            logger.info("✅ All smoke tests passed")

        return verdict

    # Map : un task par smoke test, en parallèle
    test_results = run_smoke_test.expand(test_config=SMOKE_TESTS)

    # Evaluation finale après que tous les tests aient run (success or fail)
    evaluate_results(test_results)


def _trigger_rollback_workflow(verdict: dict) -> None:
    """Trigger le workflow GitHub Actions de rollback via API."""
    github_token = os.environ.get("GITHUB_PAT")  # Personal Access Token
    if not github_token:
        logger.warning(
            "GITHUB_PAT not set, can't trigger rollback workflow automatically. "
            "Manuel : déclencher rollback_prod.yml depuis GitHub UI"
        )
        return

    repo = "Stefen-Taime/mcs-data-platform"  # à parametrer si besoin
    url = f"https://api.github.com/repos/{repo}/actions/workflows/rollback_prod.yml/dispatches"

    response = requests.post(
        url,
        headers={
            "Authorization": f"token {github_token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
        },
        json={
            "ref": "main",
            "inputs": {
                "reason": (
                    f"Smoke tests failed: "
                    f"{', '.join(verdict['critical_fail_names'])}"
                ),
                "auto_triggered": "true",
            },
        },
        timeout=30,
    )

    if response.status_code == 204:
        logger.info("✅ Rollback workflow triggered successfully")
    else:
        logger.error(
            "❌ Failed to trigger rollback : %d %s",
            response.status_code,
            response.text,
        )


def _send_slack_alert(verdict: dict) -> None:
    """Send Slack notification (Phase 8 will refactor)."""
    try:
        slack_token = Variable.get("slack_webhook_url", default_var=None)
    except Exception:  # noqa: BLE001
        slack_token = None
    if not slack_token:
        logger.info("Slack webhook not configured (Phase 8). Verdict: %s", verdict)
        return

    emoji = "🚨" if verdict["critical_fails"] else "⚠️"
    message = (
        f"{emoji} *Smoke tests post-deploy*\n"
        f"Action : {verdict['action']}\n"
        f"Critical fails : {verdict['critical_fail_names'] or 'none'}\n"
        f"Warning fails : {verdict['warning_fail_names'] or 'none'}"
    )

    requests.post(slack_token, json={"text": message}, timeout=10)


def _trigger_pagerduty_incident(verdict: dict) -> None:
    """Trigger PagerDuty incident pour escalation au on-call."""
    try:
        # Lazy import : permet de skip si script pas encore packagé
        import sys
        sys.path.insert(0, "/usr/local/airflow")
        from scripts.pagerduty_notify import alert_smoke_test_failure

        alert_smoke_test_failure(
            critical_fails=verdict["critical_fail_names"],
            total_tests=verdict["total_tests"],
            passed=verdict["passed"],
        )
    except Exception as exc:  # noqa: BLE001
        # PagerDuty failure ne doit pas bloquer le rollback
        logger.exception("Failed to trigger PagerDuty incident : %s", exc)


smoke_tests_post_deploy()
