"""
=============================================================================
DAG : master_pipeline (ALTERNATIVE pattern)
=============================================================================
Pattern alternatif : 1 master DAG qui orchestre ingestion + transformation
explicitement (pas via Datasets).

Pourquoi avoir les deux patterns :
- Datasets (ingest + transform séparés) : pattern moderne 2026, idéal pour
  des DAGs maintenus par des équipes différentes
- Master DAG : pattern classique, plus simple à debugger et à monitorer
  end-to-end. Ideal quand 1 équipe possède tout le pipeline.

Pour le POC Belron : montrer les 2 patterns et expliquer quand utiliser quoi.

DESACTIVÉ par défaut (is_paused_upon_creation=True) — activer dans l'UI Airflow
si on préfère ce pattern à dataset-driven.
=============================================================================
"""

from __future__ import annotations

from datetime import timedelta

import pendulum
from airflow.models.dag import DAG
from airflow.operators.empty import EmptyOperator
from airflow.operators.trigger_dagrun import TriggerDagRunOperator
from airflow.sensors.external_task import ExternalTaskSensor
from cosmos import DbtTaskGroup

from include.config.cosmos_config import (
    get_execution_config,
    get_profile_config,
    get_project_config,
    get_render_config,
    should_install_dbt_deps,
)

default_args = {
    "owner": "data-engineering",
    "depends_on_past": False,
    "retries": 2,
    "retry_delay": timedelta(minutes=5),
}

with DAG(
    dag_id="master_pipeline",
    description=(
        "Master pipeline : ingestion + dbt transform + notify. "
        "Pattern monolithique alternative au dataset-driven."
    ),
    schedule="0 6 * * *",  # 6h AM EST daily
    start_date=pendulum.datetime(2026, 1, 1, tz="America/Montreal"),
    catchup=False,
    default_args=default_args,
    tags=["mcs", "master", "alternative-pattern"],
    doc_md=__doc__,
    is_paused_upon_creation=True,  # ⚠️ Désactivé par défaut
    max_active_runs=1,
) as dag:

    start = EmptyOperator(task_id="start")

    # -------------------------------------------------------------------------
    # Trigger ingestion DAG et attend qu'il soit fini
    # -------------------------------------------------------------------------
    trigger_ingestion = TriggerDagRunOperator(
        task_id="trigger_ingestion",
        trigger_dag_id="ingest_open_source_data",
        wait_for_completion=True,
        poke_interval=30,
        deferrable=True,  # Async sensor : libère le worker pendant l'attente
    )

    # -------------------------------------------------------------------------
    # dbt staging
    # -------------------------------------------------------------------------
    # Les snapshots lisent les vues staging via ref(); elles doivent donc exister
    # avant dbt snapshot, surtout lors d'un premier deploy d'environnement.
    # -------------------------------------------------------------------------
    staging = DbtTaskGroup(
        group_id="staging",
        project_config=get_project_config(),
        profile_config=get_profile_config(),
        execution_config=get_execution_config(),
        render_config=get_render_config(select=["tag:staging"]),
        operator_args={"install_deps": should_install_dbt_deps()},
    )

    # -------------------------------------------------------------------------
    # dbt snapshots
    # -------------------------------------------------------------------------
    snapshots = DbtTaskGroup(
        group_id="snapshots",
        project_config=get_project_config(),
        profile_config=get_profile_config(),
        execution_config=get_execution_config(),
        render_config=get_render_config(select=["resource_type:snapshot"]),
        operator_args={"install_deps": should_install_dbt_deps()},
    )

    # -------------------------------------------------------------------------
    # dbt models
    # -------------------------------------------------------------------------
    models = DbtTaskGroup(
        group_id="models",
        project_config=get_project_config(),
        profile_config=get_profile_config(),
        execution_config=get_execution_config(),
        render_config=get_render_config(
            exclude=["resource_type:snapshot", "resource_type:seed", "tag:staging"],
        ),
        operator_args={"install_deps": should_install_dbt_deps()},
    )

    # -------------------------------------------------------------------------
    # Notify (Phase 8 : Slack notification)
    # -------------------------------------------------------------------------
    notify_success = EmptyOperator(
        task_id="notify_success",
        trigger_rule="all_success",
    )

    end = EmptyOperator(task_id="end", trigger_rule="all_done")

    # -------------------------------------------------------------------------
    # Dependencies
    # -------------------------------------------------------------------------
    start >> trigger_ingestion >> staging >> snapshots >> models >> notify_success >> end
