"""
=============================================================================
DAG : ingest_open_source_data
=============================================================================
Ingest les sources depuis le repo GitHub Stefen-Taime/open-source-data
vers Snowflake RAW (Iceberg tables).

Flow :
    GitHub raw URL ──► fetch HTTP ──► upload S3 landing ──► COPY INTO Iceberg RAW

Pattern :
- TaskGroup par domaine (user, company, commerce, stripe)
- Airflow Datasets émis à la fin → trigger automatique du DAG dbt_transform
- Schedule daily 6h AM EST

Critical : utilise `EmptyOperator` final qui émet un Dataset par domaine pour
data-aware scheduling.
=============================================================================
"""

from __future__ import annotations

import logging
from datetime import timedelta
from io import BytesIO

import pendulum
import requests
from airflow.decorators import dag, task, task_group
from airflow.models import Variable
from airflow.providers.amazon.aws.hooks.s3 import S3Hook

from include.config.datasets import RAW_SOURCE_DATASETS
from include.config.sources import SOURCES, SourceConfig
from include.helpers.slack_callback import notify_failure_callback
from include.helpers.snowflake_helpers import (
    get_database_for_target,
    get_snowflake_connection_kwargs,
    get_warehouse_for_workload,
)

logger = logging.getLogger(__name__)

# =============================================================================
# Datasets : 1 par domaine
# =============================================================================
# Chaque dataset représente l'état "RAW.X est à jour pour la run du jour".
# Le DAG dbt_transform est schedulé sur ces datasets → run quand TOUS sont
# fresh (Airflow attend que tous les Datasets aient été updated).
# =============================================================================

DATASETS = RAW_SOURCE_DATASETS


# =============================================================================
# DAG default args
# =============================================================================
default_args = {
    "owner": "data-engineering",
    "depends_on_past": False,
    "retries": 3,
    "retry_delay": timedelta(minutes=5),
    "retry_exponential_backoff": True,
    "max_retry_delay": timedelta(minutes=30),
    "email_on_failure": False,
    "email_on_retry": False,
    "on_failure_callback": notify_failure_callback,
}


@dag(
    dag_id="ingest_open_source_data",
    description="Ingest open-source-data GitHub → S3 → Snowflake Iceberg RAW",
    schedule="0 6 * * *",  # Daily 6h AM (heure Airflow = TZ deployment)
    start_date=pendulum.datetime(2026, 1, 1, tz="America/Montreal"),
    catchup=False,
    default_args=default_args,
    tags=["mcs", "ingestion", "raw"],
    doc_md=__doc__,
    max_active_runs=1,
    dagrun_timeout=timedelta(hours=1),
)
def ingest_open_source_data():
    """Ingestion daily des 4 domaines depuis GitHub vers Snowflake RAW."""

    # =========================================================================
    # TaskGroup factory : 1 group par domaine
    # =========================================================================
    def create_ingestion_taskgroup(source: SourceConfig):
        """Crée un TaskGroup pour ingérer un domaine."""

        @task_group(group_id=f"ingest_{source.name}")
        def ingestion_group():
            """Pipeline pour 1 domaine : fetch → upload S3 → COPY INTO Snowflake."""

            @task(task_id="fetch_from_github")
            def fetch_from_github(**context) -> bytes:
                """
                Fetch le fichier depuis GitHub raw URL.

                Returns:
                    Bytes du fichier (XCom-pushed mais limité à ~48KB par défaut.
                    Pour les gros fichiers, utiliser custom XCom backend ou
                    skip XCom et upload S3 directement).
                """
                base_url = Variable.get("github_open_source_data_base_url")
                url = f"{base_url}/{source.github_path}"

                logger.info("Fetching %s", url)
                response = requests.get(url, timeout=120)
                response.raise_for_status()

                content = response.content
                logger.info(
                    "Fetched %d bytes for domain %s (format=%s)",
                    len(content),
                    source.name,
                    source.file_format,
                )

                # Validation basique du format
                if source.file_format == "json":
                    import json
                    try:
                        data = json.loads(content)
                        record_count = len(data) if isinstance(data, list) else 1
                        logger.info("JSON valid : %d records", record_count)
                    except json.JSONDecodeError as e:
                        raise ValueError(
                            f"Source {source.name} : JSON invalide ({e})"
                        ) from e
                elif source.file_format == "csv":
                    # Sanity check : au moins 1 newline (header + au moins 1 row)
                    if content.count(b"\n") < 1:
                        raise ValueError(
                            f"Source {source.name} : CSV vide ou malformé"
                        )

                return content

            @task(task_id="upload_to_s3_landing")
            def upload_to_s3(content: bytes, **context) -> str:
                """
                Upload le contenu vers S3 landing avec partitioning par date.

                Returns:
                    S3 key complète du fichier uploadé.
                """
                logical_date = context["logical_date"]
                date_partition = logical_date.strftime("%Y/%m/%d")

                bucket = Variable.get("s3_landing_bucket")
                s3_key = (
                    f"{source.s3_landing_prefix}"
                    f"dt={date_partition}/"
                    f"{source.name}_{logical_date.strftime('%Y%m%dT%H%M%S')}"
                    f".{source.file_format}"
                )

                hook = S3Hook(aws_conn_id="aws_default")
                hook.load_bytes(
                    bytes_data=content,
                    key=s3_key,
                    bucket_name=bucket,
                    replace=True,
                )

                logger.info("Uploaded to s3://%s/%s", bucket, s3_key)
                return f"s3://{bucket}/{s3_key}"

            @task(task_id="copy_into_snowflake_raw", outlets=[DATASETS[source.name]])
            def copy_into_snowflake(s3_path: str, **context) -> dict:
                """
                COPY INTO la table Iceberg RAW depuis S3.

                Émet le Dataset correspondant en sortie (data-aware scheduling).
                """
                import snowflake.connector

                database = get_database_for_target()
                warehouse = get_warehouse_for_workload("ingest")

                # Connection en mode RSA key-pair JWT
                conn_kwargs = get_snowflake_connection_kwargs(
                    role="MCS_AIRFLOW_OPERATOR",
                    warehouse=warehouse,
                    database=database,
                    schema="RAW",
                )

                # Stage path : on extrait le bucket+path du s3_path complet
                # s3_path = "s3://bucket/key" → on a besoin du key seulement
                # vu qu'on utilise le stage MCS_S3_LANDING_STAGE qui pointe sur le bucket
                s3_key = s3_path.replace(
                    f"s3://{Variable.get('s3_landing_bucket')}/", ""
                )

                if source.file_format == "json":
                    file_format_clause = "FILE_FORMAT = (TYPE = JSON STRIP_OUTER_ARRAY = TRUE)"
                else:  # csv
                    file_format_clause = (
                        "FILE_FORMAT = (TYPE = CSV "
                        "FIELD_DELIMITER = ',' "
                        "SKIP_HEADER = 1 "
                        "FIELD_OPTIONALLY_ENCLOSED_BY = '\"' "
                        "NULL_IF = ('NULL', 'null', '') "
                        "EMPTY_FIELD_AS_NULL = TRUE)"
                    )

                # COPY INTO la table Iceberg
                # On ajoute dt_current_timestamp = CURRENT_TIMESTAMP à l'ingestion
                copy_sql = f"""
                    COPY INTO {database}.RAW.{source.snowflake_table}
                    FROM @MCS_S3_LANDING_STAGE/{s3_key}
                    {file_format_clause}
                    ON_ERROR = 'ABORT_STATEMENT'
                    FORCE = TRUE
                """

                logger.info("Executing COPY INTO :\n%s", copy_sql)

                with snowflake.connector.connect(**conn_kwargs) as conn:
                    with conn.cursor() as cursor:
                        cursor.execute(f"USE WAREHOUSE {warehouse}")
                        cursor.execute(copy_sql)
                        result = cursor.fetchall()

                        # Aussi : update le timestamp d'ingestion
                        cursor.execute(
                            f"UPDATE {database}.RAW.{source.snowflake_table} "
                            f"SET dt_current_timestamp = CURRENT_TIMESTAMP() "
                            f"WHERE dt_current_timestamp IS NULL"
                        )

                summary = {
                    "domain": source.name,
                    "rows_loaded": result[0][2] if result else 0,
                    "s3_path": s3_path,
                }
                logger.info("Loaded into Snowflake : %s", summary)
                return summary

            # Chaining
            content = fetch_from_github()
            s3_path = upload_to_s3(content)
            summary = copy_into_snowflake(s3_path)

            return summary

        return ingestion_group()

    # =========================================================================
    # Crée 1 TaskGroup par domaine, parallèle
    # =========================================================================
    [create_ingestion_taskgroup(source) for source in SOURCES]


# Instantiation du DAG (TaskFlow API style)
ingest_open_source_data()
