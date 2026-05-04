"""
Airflow Datasets partagés entre les DAGs.

Ce module reste dans include/ pour éviter qu'un DAG importe un autre fichier de
DAG et que Airflow baggue accidentellement le même dag_id deux fois.
"""

from __future__ import annotations

from airflow.datasets import Dataset

from include.config.sources import SOURCES

RAW_SOURCE_DATASETS = {
    source.name: Dataset(
        f"snowflake://MCS_DWH/RAW/{source.snowflake_table}",
        extra={"format": source.file_format, "domain": source.name},
    )
    for source in SOURCES
}
