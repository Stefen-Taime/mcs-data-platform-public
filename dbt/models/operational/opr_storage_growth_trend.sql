{{
    config(
        materialized='incremental',
        unique_key=['usage_date', 'database_name'],
        on_schema_change='append_new_columns',
        cluster_by=['usage_date'],
        tags=['operational', 'finops', 'monitoring']
    )
}}

-- =============================================================================
-- opr_storage_growth_trend
-- =============================================================================
-- Storage usage par database par jour. Trend sur 90 jours pour anticiper coûts.
--
-- Snowflake pricing storage : ~$23 per TB-mois (2026, region us-east-1).
-- =============================================================================

WITH source AS (
    SELECT
        database_name,
        usage_date,
        AVG(average_database_bytes)  AS avg_bytes,
        AVG(average_failsafe_bytes)  AS avg_failsafe_bytes
    FROM {{ source('snowflake_account_usage', 'DATABASE_STORAGE_USAGE_HISTORY') }}
    WHERE database_name LIKE 'MCS_%'

    {% if is_incremental() %}
        AND usage_date > (SELECT COALESCE(MAX(usage_date), DATE '2020-01-01') FROM {{ this }})
    {% endif %}

    GROUP BY database_name, usage_date
)

SELECT
    usage_date,
    database_name,
    ROUND(avg_bytes / 1024.0 / 1024 / 1024, 2)                  AS avg_gb,
    ROUND(avg_failsafe_bytes / 1024.0 / 1024 / 1024, 2)         AS avg_failsafe_gb,
    -- Estimation cost : $23/TB-mois → ~$0.77/TB-jour
    ROUND(
        (avg_bytes + avg_failsafe_bytes) / 1024.0 / 1024 / 1024 / 1024 * (23 / 30.0),
        4
    )                                                            AS estimated_daily_cost_usd,

    -- Day-over-day growth %
    LAG(avg_bytes) OVER (PARTITION BY database_name ORDER BY usage_date) AS prev_day_bytes,
    ROUND(
        (avg_bytes - LAG(avg_bytes) OVER (PARTITION BY database_name ORDER BY usage_date))
        / NULLIF(LAG(avg_bytes) OVER (PARTITION BY database_name ORDER BY usage_date), 0)
        * 100,
        2
    )                                                            AS daily_growth_pct,

    CURRENT_TIMESTAMP()                                          AS dbt_loaded_at
FROM source
