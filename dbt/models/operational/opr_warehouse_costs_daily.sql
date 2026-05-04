{{
    config(
        materialized='incremental',
        unique_key=['usage_date', 'warehouse_name'],
        on_schema_change='append_new_columns',
        cluster_by=['usage_date'],
        tags=['operational', 'finops', 'monitoring']
    )
}}

-- =============================================================================
-- opr_warehouse_costs_daily
-- =============================================================================
-- Coûts Snowflake par warehouse par jour.
-- Source : SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
--
-- Pricing : on utilise $3/credit (Snowflake Standard tier 2026).
-- Pour un POC c'est OK; en prod on lit le pricing réel depuis le contrat.
--
-- Pattern : incremental → on append seulement les jours pas encore dans la table.
-- =============================================================================

WITH source AS (
    SELECT
        warehouse_name,
        DATE(start_time) AS usage_date,
        SUM(credits_used)                AS credits_used,
        SUM(credits_used_compute)        AS credits_used_compute,
        SUM(credits_used_cloud_services) AS credits_used_cloud_services
    FROM {{ source('snowflake_account_usage', 'WAREHOUSE_METERING_HISTORY') }}
    WHERE warehouse_name LIKE 'MCS_%'

    {% if is_incremental() %}
        AND DATE(start_time) > (SELECT COALESCE(MAX(usage_date), DATE '2020-01-01') FROM {{ this }})
    {% endif %}

    GROUP BY warehouse_name, DATE(start_time)
)

SELECT
    usage_date,
    warehouse_name,
    ROUND(credits_used, 4)                        AS credits_used,
    ROUND(credits_used_compute, 4)                AS credits_used_compute,
    ROUND(credits_used_cloud_services, 4)         AS credits_used_cloud_services,

    -- Cost estimation : $3/credit (Snowflake Standard tier en 2026)
    -- Adjust si vous avez Enterprise ($4) ou Business Critical ($5)
    ROUND(credits_used * 3, 2)                    AS estimated_cost_usd,

    -- Tags pour breakdown
    CASE
        WHEN warehouse_name LIKE 'MCS_DEV%'  THEN 'DEV'
        WHEN warehouse_name LIKE 'MCS_QA%'   THEN 'QA'
        WHEN warehouse_name LIKE 'MCS_PROD%' THEN 'PROD'
        WHEN warehouse_name LIKE 'MCS_CI%'   THEN 'CI'
        ELSE 'OTHER'
    END                                           AS environment,

    CASE
        WHEN warehouse_name LIKE '%DBT%'    THEN 'TRANSFORMATION'
        WHEN warehouse_name LIKE '%INGEST%' THEN 'INGESTION'
        WHEN warehouse_name LIKE '%LOAD%'   THEN 'LOAD'
        ELSE 'OTHER'
    END                                           AS workload_type,

    CURRENT_TIMESTAMP()                           AS dbt_loaded_at
FROM source
