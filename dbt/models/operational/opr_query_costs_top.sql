{{
    config(
        materialized='table',
        tags=['operational', 'finops', 'monitoring']
    )
}}

-- =============================================================================
-- opr_query_costs_top
-- =============================================================================
-- Top 100 queries les plus chères des 30 derniers jours.
-- Use case : identifier les optims potentielles (queries qui scan TB de data,
-- queries qui s'exécutent souvent et accumulent du coût).
--
-- Refresh : full refresh chaque run (table small, < 100 rows).
-- =============================================================================

WITH ranked_queries AS (
    SELECT
        query_id,
        user_name,
        warehouse_name,
        role_name,
        query_type,
        execution_status,
        LEFT(query_text, 500)                        AS query_text_excerpt,
        ROUND(execution_time / 1000.0, 2)            AS execution_seconds,
        ROUND(bytes_scanned / 1024.0 / 1024 / 1024, 2) AS gb_scanned,
        ROUND(credits_used_cloud_services, 4)        AS credits_used,
        ROUND(credits_used_cloud_services * 3, 2)    AS estimated_cost_usd,
        start_time,
        end_time
    FROM {{ source('snowflake_account_usage', 'QUERY_HISTORY') }}
    WHERE start_time >= DATEADD(day, -30, CURRENT_TIMESTAMP())
        AND warehouse_name LIKE 'MCS_%'
        AND execution_status = 'SUCCESS'
        AND credits_used_cloud_services IS NOT NULL
        -- Filtrer les queries triviales (< 1s, < 1MB) pour focus sur les coûteuses
        AND execution_time > 1000
)

SELECT
    *,
    -- Rank par coût total (les top sont les premiers à optimiser)
    ROW_NUMBER() OVER (ORDER BY credits_used DESC NULLS LAST) AS cost_rank
FROM ranked_queries
QUALIFY cost_rank <= 100
ORDER BY credits_used DESC NULLS LAST
