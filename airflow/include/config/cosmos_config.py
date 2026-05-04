"""
Configuration Cosmos partagée entre tous les DAGs dbt.

Pattern : on définit ProfileConfig + ExecutionConfig + RenderConfig une seule
fois ici, et les DAGs les importent. Single source of truth pour la config
Cosmos.
"""

from __future__ import annotations

import os
from pathlib import Path

from cosmos import (
    ExecutionConfig,
    ExecutionMode,
    InvocationMode,
    LoadMode,
    ProfileConfig,
    ProjectConfig,
    RenderConfig,
    TestBehavior,
)
from cosmos.profiles import SnowflakeEncryptedPrivateKeyPemProfileMapping

# =============================================================================
# Paths
# =============================================================================
# Le dbt project est sync dans include/dbt/ par la CI (rsync depuis ../dbt/)
DBT_PROJECT_PATH = Path("/usr/local/airflow/include/dbt")
DBT_MANIFEST_PATH = DBT_PROJECT_PATH / "target" / "manifest.json"
DBT_EXECUTABLE = Path("/usr/local/airflow/dbt_venv/bin/dbt")


# =============================================================================
# Project Config
# =============================================================================
# Pattern : on fournit un manifest pré-généré via LoadMode.DBT_MANIFEST.
# Ça évite à Cosmos de parser le projet à chaque DAG load (peut prendre 1h+
# sur des gros projets — bottleneck connu sur AWS MWAA).
#
# Le manifest est généré par `dbt parse` dans la CI, copié dans include/dbt/target/
# avant le deploy Astro.
# =============================================================================

def get_project_config() -> ProjectConfig:
    """Retourne la ProjectConfig dbt pour Cosmos."""
    if DBT_MANIFEST_PATH.exists():
        # Production path : utilise le manifest pré-généré
        return ProjectConfig(
            dbt_project_path=DBT_PROJECT_PATH,
            manifest_path=DBT_MANIFEST_PATH,
        )
    # Fallback (dev local sans manifest généré)
    return ProjectConfig(dbt_project_path=DBT_PROJECT_PATH)


def should_install_dbt_deps() -> bool:
    """Installe les deps dbt seulement quand Cosmos doit fallback sur dbt ls."""
    return not DBT_MANIFEST_PATH.exists()


# =============================================================================
# Profile Config (auth via clé RSA Snowflake)
# =============================================================================
# Pattern : on utilise les Airflow connections (pas un profiles.yml).
# La connection 'snowflake_default' est définie via airflow_settings.yaml en
# local, et via env vars + Astro Secret Manager en prod.
#
# Cosmos génère un profiles.yml dynamique à partir de la connection.
# =============================================================================

def get_profile_config(target: str | None = None) -> ProfileConfig:
    """
    Retourne la ProfileConfig pour Cosmos avec auth RSA key-pair.

    Args:
        target: Target dbt à utiliser. Si None, lit depuis env DBT_TARGET.
    """
    target = target or os.environ.get("DBT_TARGET", "dev")

    return ProfileConfig(
        profile_name="mcs_data_platform",
        target_name=target,
        profile_mapping=SnowflakeEncryptedPrivateKeyPemProfileMapping(
            conn_id="snowflake_default",
            profile_args={
                "database": _get_database_for_target(target),
                "schema": "ANALYTICS",  # Override par dbt generate_schema_name
                "warehouse": f"MCS_{target.upper()}_DBT_WH",
                "role": "MCS_DBT_TRANSFORMER",
                "threads": 8,
            },
        ),
    )


def _get_database_for_target(target: str) -> str:
    """Map target → database Snowflake."""
    return {
        "dev": "MCS_DEV_DWH",
        "qa": "MCS_QA_DWH",
        "prod": "MCS_PROD_DWH",
    }.get(target.lower(), "MCS_DEV_DWH")


# =============================================================================
# Execution Config
# =============================================================================
# ExecutionMode.LOCAL : exécute dbt sur le worker Airflow, mais via le binaire
# dbt du venv séparé créé par le Dockerfile. C'est le pattern recommandé par
# Cosmos pour éviter les conflits de deps tout en gardant un build simple.
#
# InvocationMode.SUBPROCESS : indispensable ici, car dbt n'est pas installé dans
# le venv Airflow principal. Le mode DBT_RUNNER suppose que les modules dbt sont
# importables par le process Airflow.
# =============================================================================

def get_execution_config() -> ExecutionConfig:
    """ExecutionConfig pointant vers le venv dbt isolé."""
    return ExecutionConfig(
        execution_mode=ExecutionMode.LOCAL,
        dbt_executable_path=str(DBT_EXECUTABLE),
        invocation_mode=InvocationMode.SUBPROCESS,
    )


# =============================================================================
# Render Config
# =============================================================================
# - test_behavior=AFTER_EACH : tests immédiatement après le modèle (default)
#   → catch les erreurs ASAP, évite de continuer un DAG cassé
#
# - load_method=DBT_MANIFEST si le manifest pré-généré existe.
# - fallback DBT_LS si le manifest manque (ex: astro dev parse local / premier
#   deploy) en utilisant le dbt du venv isolé.
#
# - emit_datasets=True : émet des Airflow Datasets pour data-aware scheduling
#   → permet aux DAGs downstream de réagir automatiquement à la fin du build
# =============================================================================

def get_render_config(
    select: list[str] | None = None,
    exclude: list[str] | None = None,
) -> RenderConfig:
    """
    RenderConfig avec selectors optionnels.

    Args:
        select: Liste de selectors dbt (ex: ["staging+", "tag:finance"])
        exclude: Liste à exclure (ex: ["config.materialized:snapshot"])
    """
    install_deps = should_install_dbt_deps()

    return RenderConfig(
        load_method=LoadMode.DBT_LS if install_deps else LoadMode.DBT_MANIFEST,
        test_behavior=TestBehavior.AFTER_EACH,
        emit_datasets=True,
        dbt_executable_path=str(DBT_EXECUTABLE),
        invocation_mode=InvocationMode.SUBPROCESS,
        dbt_deps=install_deps,
        select=select or [],
        exclude=exclude or [],
    )
