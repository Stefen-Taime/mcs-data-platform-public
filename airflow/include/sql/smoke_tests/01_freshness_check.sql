-- =============================================================================
-- Smoke test : freshness des marts
-- =============================================================================
-- Vérifie que les marts critiques contiennent des données récentes (<24h).
-- Si le smoke test échoue → rollback automatique en Phase 7.
--
-- Threshold : 24 heures. Au-delà, c'est qu'un deploy a cassé l'ingestion ou
-- que le DAG n'a pas tourné.
-- =============================================================================

WITH mart_freshness AS (
    SELECT
        'fct_orders'           AS mart_name,
        MAX(loaded_at)         AS last_loaded_at,
        COUNT(*)               AS total_rows
    FROM {{ database }}.MRT.fct_orders

    UNION ALL

    SELECT
        'fct_payments',
        MAX(loaded_at),
        COUNT(*)
    FROM {{ database }}.MRT.fct_payments

    UNION ALL

    SELECT
        'dim_users',
        MAX(dim_loaded_at),
        COUNT(*)
    FROM {{ database }}.MRT.dim_users

    UNION ALL

    SELECT
        'dim_companies',
        MAX(dim_loaded_at),
        COUNT(*)
    FROM {{ database }}.MRT.dim_companies
)

SELECT
    mart_name,
    last_loaded_at,
    total_rows,
    DATEDIFF('hour', last_loaded_at, CURRENT_TIMESTAMP()) AS hours_since_last_load,
    CASE
        WHEN DATEDIFF('hour', last_loaded_at, CURRENT_TIMESTAMP()) > 24 THEN 'FAIL_STALE'
        WHEN total_rows = 0 THEN 'FAIL_EMPTY'
        ELSE 'PASS'
    END AS smoke_test_status
FROM mart_freshness
ORDER BY mart_name
