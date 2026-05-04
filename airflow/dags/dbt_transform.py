"""
=============================================================================
DAG : dbt_transform
=============================================================================
Transforme la donnée RAW (Iceberg) en MRT (tables natives Snowflake) via dbt.

Pattern Cosmos critique :
- 2 TaskGroups séparés : SNAPSHOTS d'abord, puis MODELS
  → si on les met dans le même DbtTaskGroup/DbtDag, l'ordre n'est pas garanti
- ExecutionMode.LOCAL + dbt_executable_path : dbt dans son venv isolé
- LoadMode.DBT_MANIFEST : utilise le manifest pré-généré (10x plus rapide)
- emit_datasets=True : émet des Datasets pour les downstream consumers

Schedule : data-aware (réagit aux Datasets émis par ingest_open_source_data)
=============================================================================
"""

from __future__ import annotations

from datetime import timedelta

import pendulum
from airflow.models.dag import DAG
from airflow.operators.empty import EmptyOperator
from cosmos import DbtTaskGroup

from include.config.cosmos_config import (
    get_execution_config,
    get_profile_config,
    get_project_config,
    get_render_config,
    should_install_dbt_deps,
)
from include.config.datasets import RAW_SOURCE_DATASETS
from include.helpers.slack_callback import notify_failure_callback

# =============================================================================
# DAG default args
# =============================================================================
default_args = {
    "owner": "data-engineering",
    "depends_on_past": False,
    "retries": 2,
    "retry_delay": timedelta(minutes=5),
    "email_on_failure": False,
    "email_on_retry": False,
    "on_failure_callback": notify_failure_callback,
}


# =============================================================================
# Dag : dbt_transform
# =============================================================================
# Schedule : data-aware. Le DAG run quand TOUS les Datasets de l'ingestion sont
# fresh (= toutes les sources ont été ingérées avec succès dans le run du jour).
# =============================================================================

with DAG(
    dag_id="dbt_transform",
    description="dbt build : snapshots + staging + intermediate + marts (avec tests)",
    schedule=list(RAW_SOURCE_DATASETS.values()),  # Data-aware : trigger quand sources fresh
    start_date=pendulum.datetime(2026, 1, 1, tz="America/Montreal"),
    catchup=False,
    default_args=default_args,
    tags=["mcs", "dbt", "transformation"],
    doc_md=__doc__,
    max_active_runs=1,
    dagrun_timeout=timedelta(hours=2),
) as dag:

    # -------------------------------------------------------------------------
    # Task : start (placeholder pour visualisation du DAG)
    # -------------------------------------------------------------------------
    start = EmptyOperator(task_id="start")

    # -------------------------------------------------------------------------
    # TaskGroup 1 : STAGING
    # -------------------------------------------------------------------------
    # Les snapshots lisent les vues staging via ref(); elles doivent donc exister
    # avant dbt snapshot, surtout lors d'un premier deploy d'environnement.
    # -------------------------------------------------------------------------
    staging = DbtTaskGroup(
        group_id="staging",
        project_config=get_project_config(),
        profile_config=get_profile_config(),
        execution_config=get_execution_config(),
        render_config=get_render_config(
            select=["tag:staging"],
        ),
        operator_args={
            "install_deps": should_install_dbt_deps(),
            "full_refresh": False,
        },
        default_args={
            "retries": 2,
            "retry_delay": timedelta(minutes=2),
        },
    )

    # -------------------------------------------------------------------------
    # TaskGroup 2 : SNAPSHOTS (SCD Type 2)
    # -------------------------------------------------------------------------
    # Snapshots DOIVENT tourner AVANT les models, parce que dim_users / dim_companies
    # consomment snap_users / snap_companies. Si snapshot tourne en parallèle ou
    # après, dim_* lit l'ancienne version.
    # -------------------------------------------------------------------------
    snapshots = DbtTaskGroup(
        group_id="snapshots",
        project_config=get_project_config(),
        profile_config=get_profile_config(),
        execution_config=get_execution_config(),
        render_config=get_render_config(
            select=["resource_type:snapshot"],
        ),
        operator_args={
            "install_deps": should_install_dbt_deps(),
            "full_refresh": False,
        },
        default_args={
            "retries": 2,
            "retry_delay": timedelta(minutes=2),
        },
    )

    # -------------------------------------------------------------------------
    # TaskGroup 3 : MODELS (intermediate → marts)
    # -------------------------------------------------------------------------
    # On exclut explicitement les snapshots (déjà run au-dessus) et les seeds
    # (rare dans notre POC, mais protection).
    # Tests : run AFTER_EACH model (default Cosmos behavior, configuré dans
    # cosmos_config.py).
    # -------------------------------------------------------------------------
    models = DbtTaskGroup(
        group_id="models",
        project_config=get_project_config(),
        profile_config=get_profile_config(),
        execution_config=get_execution_config(),
        render_config=get_render_config(
            exclude=[
                "resource_type:snapshot",
                "resource_type:seed",
                "tag:staging",
            ],
        ),
        operator_args={
            "install_deps": should_install_dbt_deps(),
            "full_refresh": False,  # Incremental models utilisent leur logique merge
        },
        default_args={
            "retries": 2,
            "retry_delay": timedelta(minutes=2),
        },
    )

    # -------------------------------------------------------------------------
    # Task : source_freshness (vérifie que les sources sont à jour)
    # -------------------------------------------------------------------------
    # Cosmos a un DbtSourceFreshnessOperator dédié, mais on utilise la version
    # task décorée pour avoir plus de contrôle. Tourne en parallèle des
    # snapshots vu qu'elle dépend juste des sources, pas du build.
    # -------------------------------------------------------------------------
    source_freshness_check = EmptyOperator(
        task_id="source_freshness_placeholder",
        # Phase 8 : remplacer par DbtSourceFreshnessOperator
    )

    # -------------------------------------------------------------------------
    # Task : end (point de sortie, utile pour les hooks downstream Phase 8)
    # -------------------------------------------------------------------------
    end = EmptyOperator(
        task_id="end",
        trigger_rule="all_success",  # n'émet success que si tout a réussi
    )

    # -------------------------------------------------------------------------
    # Dependencies
    # -------------------------------------------------------------------------
    # start -> [staging, source_freshness] -> snapshots -> models -> end
    start >> [staging, source_freshness_check]
    staging >> snapshots
    snapshots >> models
    source_freshness_check >> models
    models >> end
