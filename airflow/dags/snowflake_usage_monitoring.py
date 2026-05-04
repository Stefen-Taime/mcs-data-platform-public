"""
=============================================================================
DAG : snowflake_usage_monitoring
=============================================================================
Monitoring quotidien de la consommation Snowflake.

Tracks :
- Credits consommés par warehouse (last 24h, 7d, 30d)
- Top 10 queries en credits dans la dernière journée
- Storage usage par database (Iceberg + native)
- Tables avec growth anormal (> 50% en 7 jours)

Alertes :
- WARN si un warehouse dépasse 80% de son budget mensuel
- ERROR si > 100% (resource_monitor crée déjà la sécurité hard,
  ce DAG donne le early warning avant le hard stop)

Sources : Snowflake INFORMATION_SCHEMA + ACCOUNT_USAGE views.

Schedule : daily à 8h AM EST.
=============================================================================
"""

from __future__ import annotations

import logging
from datetime import timedelta

import pendulum
from airflow.decorators import dag, task

from include.helpers.slack_callback import notify_failure_callback
from include.helpers.snowflake_helpers import (
    get_database_for_target,
    get_snowflake_connection_kwargs,
)

logger = logging.getLogger(__name__)


# =============================================================================
# Budgets mensuels par warehouse (en credits)
# =============================================================================
# À ajuster selon le usage observé. Match les resource_monitors créés en Phase 1B.
# =============================================================================
WAREHOUSE_BUDGETS = {
    "MCS_DEV_DBT_WH": 50,
    "MCS_DEV_INGEST_WH": 30,
    "MCS_QA_DBT_WH": 100,
    "MCS_QA_INGEST_WH": 50,
    "MCS_PROD_DBT_WH": 200,
    "MCS_PROD_INGEST_WH": 100,
    "MCS_CI_DBT_WH": 30,
}


default_args = {
    "owner": "data-engineering",
    "depends_on_past": False,
    "retries": 2,
    "retry_delay": timedelta(minutes=5),
    "email_on_failure": False,
    "on_failure_callback": notify_failure_callback,
}


@dag(
    dag_id="snowflake_usage_monitoring",
    description="Daily monitoring : credits per warehouse + budget alerts + top queries",
    schedule="0 13 * * *",  # 8h AM EST = 13h UTC
    start_date=pendulum.datetime(2026, 1, 1, tz="America/Montreal"),
    catchup=False,
    default_args=default_args,
    tags=["mcs", "monitoring", "snowflake"],
    doc_md=__doc__,
    max_active_runs=1,
    dagrun_timeout=timedelta(minutes=15),
)
def snowflake_usage_monitoring():
    """Monitoring quotidien de la consommation Snowflake."""

    @task(task_id="check_warehouse_credits")
    def check_warehouse_credits() -> dict:
        """
        Query SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY pour récupérer
        les credits consommés par warehouse sur les 30 derniers jours.

        Source : SNOWFLAKE.ACCOUNT_USAGE (latency : ~3h, c'est OK pour daily monitoring)
        """
        import snowflake.connector

        conn_kwargs = get_snowflake_connection_kwargs(
            role="MCS_AIRFLOW_OPERATOR",
            warehouse="MCS_PROD_DBT_WH",
            database="SNOWFLAKE",
            schema="ACCOUNT_USAGE",
        )

        # Aggregate par warehouse + window (last 24h, 7d, 30d, mois en cours)
        query = """
            WITH daily_credits AS (
                SELECT
                    warehouse_name,
                    DATE(start_time) AS usage_date,
                    SUM(credits_used) AS daily_credits
                FROM SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
                WHERE start_time >= DATEADD(day, -31, CURRENT_TIMESTAMP())
                    AND warehouse_name LIKE 'MCS_%'
                GROUP BY warehouse_name, DATE(start_time)
            )

            SELECT
                warehouse_name,
                ROUND(SUM(CASE
                    WHEN usage_date >= DATEADD(day, -1, CURRENT_DATE()) THEN daily_credits
                    ELSE 0
                END), 2) AS credits_24h,
                ROUND(SUM(CASE
                    WHEN usage_date >= DATEADD(day, -7, CURRENT_DATE()) THEN daily_credits
                    ELSE 0
                END), 2) AS credits_7d,
                ROUND(SUM(CASE
                    WHEN usage_date >= DATEADD(day, -30, CURRENT_DATE()) THEN daily_credits
                    ELSE 0
                END), 2) AS credits_30d,
                ROUND(SUM(CASE
                    WHEN MONTH(usage_date) = MONTH(CURRENT_DATE())
                     AND YEAR(usage_date) = YEAR(CURRENT_DATE())
                    THEN daily_credits
                    ELSE 0
                END), 2) AS credits_mtd
            FROM daily_credits
            GROUP BY warehouse_name
            ORDER BY credits_30d DESC
        """

        with snowflake.connector.connect(**conn_kwargs) as conn:
            with conn.cursor() as cursor:
                cursor.execute(query)
                rows = cursor.fetchall()

        usage = {row[0]: {
            "credits_24h": float(row[1]),
            "credits_7d": float(row[2]),
            "credits_30d": float(row[3]),
            "credits_mtd": float(row[4]),
        } for row in rows}

        logger.info("Warehouse usage : %s", usage)
        return usage

    @task(task_id="check_budget_alerts")
    def check_budget_alerts(usage: dict) -> dict:
        """Vérifie si un warehouse approche/dépasse son budget mensuel."""
        alerts = []
        warnings = []

        for wh, budget in WAREHOUSE_BUDGETS.items():
            mtd = usage.get(wh, {}).get("credits_mtd", 0)
            pct = (mtd / budget * 100) if budget > 0 else 0

            if pct >= 100:
                alerts.append(
                    {
                        "warehouse": wh,
                        "credits_mtd": mtd,
                        "budget": budget,
                        "pct": round(pct, 1),
                        "level": "ERROR",
                    }
                )
            elif pct >= 80:
                warnings.append(
                    {
                        "warehouse": wh,
                        "credits_mtd": mtd,
                        "budget": budget,
                        "pct": round(pct, 1),
                        "level": "WARN",
                    }
                )

        verdict = {
            "errors": alerts,
            "warnings": warnings,
            "total_warehouses": len(WAREHOUSE_BUDGETS),
            "all_clear": len(alerts) == 0 and len(warnings) == 0,
        }

        logger.info("Budget verdict : %s", verdict)

        # Send Slack si alertes
        if alerts or warnings:
            _send_budget_alert(verdict)

        return verdict

    @task(task_id="top_queries_by_credit")
    def top_queries_by_credit() -> list[dict]:
        """
        Top 10 queries les plus chères des dernières 24h.
        Utile pour identifier les optimisations possibles.
        """
        import snowflake.connector

        conn_kwargs = get_snowflake_connection_kwargs(
            role="MCS_AIRFLOW_OPERATOR",
            warehouse="MCS_PROD_DBT_WH",
            database="SNOWFLAKE",
            schema="ACCOUNT_USAGE",
        )

        # Note : credits_used_cloud_services peut être NULL pour les queries serverless
        query = """
            SELECT
                query_id,
                user_name,
                role_name,
                warehouse_name,
                LEFT(query_text, 200) AS query_text_excerpt,
                ROUND(execution_time / 1000, 2) AS execution_seconds,
                ROUND(bytes_scanned / 1024 / 1024 / 1024, 2) AS gb_scanned,
                ROUND(credits_used_cloud_services, 4) AS credits_used,
                start_time
            FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
            WHERE start_time >= DATEADD(hour, -24, CURRENT_TIMESTAMP())
                AND warehouse_name LIKE 'MCS_%'
                AND execution_time > 5000  -- > 5s
            ORDER BY credits_used_cloud_services DESC NULLS LAST
            LIMIT 10
        """

        with snowflake.connector.connect(**conn_kwargs) as conn:
            with conn.cursor() as cursor:
                cursor.execute(query)
                columns = [desc[0] for desc in cursor.description]
                rows = cursor.fetchall()

        top_queries = [dict(zip(columns, row)) for row in rows]
        logger.info("Top queries : %s", top_queries[:3])
        return top_queries

    @task(task_id="check_storage_growth")
    def check_storage_growth() -> dict:
        """
        Detecte les tables avec growth > 50% sur les 7 derniers jours.
        Indicateur potentiel de duplicate ingestion ou de bug.
        """
        import snowflake.connector

        conn_kwargs = get_snowflake_connection_kwargs(
            role="MCS_AIRFLOW_OPERATOR",
            warehouse="MCS_PROD_DBT_WH",
            database="SNOWFLAKE",
            schema="ACCOUNT_USAGE",
        )

        query = """
            WITH storage_today AS (
                SELECT
                    table_catalog,
                    table_schema,
                    table_name,
                    SUM(active_bytes + time_travel_bytes) AS bytes_today
                FROM SNOWFLAKE.ACCOUNT_USAGE.TABLE_STORAGE_METRICS
                WHERE deleted = FALSE
                    AND table_catalog LIKE 'MCS_%'
                GROUP BY 1, 2, 3
            ),

            storage_7d_ago AS (
                SELECT
                    table_catalog,
                    table_schema,
                    table_name,
                    AVG(active_bytes + time_travel_bytes) AS bytes_7d_ago
                FROM SNOWFLAKE.ACCOUNT_USAGE.TABLE_STORAGE_METRICS
                WHERE deleted = FALSE
                    AND table_catalog LIKE 'MCS_%'
                    AND DATE(usage_date) BETWEEN DATEADD(day, -8, CURRENT_DATE())
                                               AND DATEADD(day, -6, CURRENT_DATE())
                GROUP BY 1, 2, 3
            )

            SELECT
                today.table_catalog,
                today.table_schema,
                today.table_name,
                ROUND(today.bytes_today / 1024 / 1024 / 1024, 2) AS gb_today,
                ROUND(COALESCE(prev.bytes_7d_ago, 0) / 1024 / 1024 / 1024, 2) AS gb_7d_ago,
                ROUND(
                    CASE
                        WHEN COALESCE(prev.bytes_7d_ago, 0) = 0 THEN 0
                        ELSE (today.bytes_today - prev.bytes_7d_ago) / prev.bytes_7d_ago * 100
                    END,
                    1
                ) AS growth_pct
            FROM storage_today AS today
            LEFT JOIN storage_7d_ago AS prev
                USING (table_catalog, table_schema, table_name)
            WHERE today.bytes_today > 1024 * 1024 * 100  -- ignore < 100MB
            HAVING growth_pct > 50
            ORDER BY growth_pct DESC
            LIMIT 20
        """

        with snowflake.connector.connect(**conn_kwargs) as conn:
            with conn.cursor() as cursor:
                cursor.execute(query)
                columns = [desc[0] for desc in cursor.description]
                rows = cursor.fetchall()

        anomalies = [dict(zip(columns, row)) for row in rows]
        logger.info("Storage anomalies : %s", anomalies)
        return {"anomalies": anomalies}

    # Pipeline
    usage = check_warehouse_credits()
    verdict = check_budget_alerts(usage)
    top_q = top_queries_by_credit()
    storage = check_storage_growth()


def _send_budget_alert(verdict: dict) -> None:
    """Send Slack alert pour budget warnings/errors."""
    import os

    import requests

    webhook = os.environ.get("SLACK_WEBHOOK_URL")
    if not webhook:
        return

    blocks = [
        {
            "type": "header",
            "text": {"type": "plain_text", "text": "💰 Snowflake Budget Alert"},
        }
    ]

    if verdict["errors"]:
        error_text = "\n".join(
            f"❌ *{e['warehouse']}* : {e['credits_mtd']:.1f} / {e['budget']} credits "
            f"(*{e['pct']}%* MTD)"
            for e in verdict["errors"]
        )
        blocks.append(
            {
                "type": "section",
                "text": {
                    "type": "mrkdwn",
                    "text": f"*Over budget (≥100%):*\n{error_text}",
                },
            }
        )

    if verdict["warnings"]:
        warn_text = "\n".join(
            f"⚠️ *{w['warehouse']}* : {w['credits_mtd']:.1f} / {w['budget']} credits "
            f"(*{w['pct']}%* MTD)"
            for w in verdict["warnings"]
        )
        blocks.append(
            {
                "type": "section",
                "text": {
                    "type": "mrkdwn",
                    "text": f"*Approaching budget (≥80%):*\n{warn_text}",
                },
            }
        )

    blocks.append(
        {
            "type": "section",
            "text": {
                "type": "mrkdwn",
                "text": (
                    "*Action :* Review usage dans Snowsight > Admin > Usage. "
                    "Considérer auto-suspend des warehouses ou query optimization."
                ),
            },
        }
    )

    requests.post(webhook, json={"text": "Snowflake budget alert", "blocks": blocks}, timeout=10)


snowflake_usage_monitoring()
