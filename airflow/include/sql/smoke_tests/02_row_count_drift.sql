-- =============================================================================
-- Smoke test : row count drift vs baseline 7-day moving average
-- =============================================================================
-- Détecte les drops/spikes anormaux en row count qui indiqueraient un problème
-- d'ingestion ou de transformation.
--
-- Threshold : ±50% du moving average sur 7 jours. Au-delà = anomalie.
-- =============================================================================

WITH today_counts AS (
    SELECT
        'fct_orders' AS mart_name,
        COUNT(*) AS today_count
    FROM {{ database }}.MRT.fct_orders
    WHERE DATE(loaded_at) = CURRENT_DATE()

    UNION ALL

    SELECT
        'fct_payments',
        COUNT(*)
    FROM {{ database }}.MRT.fct_payments
    WHERE DATE(loaded_at) = CURRENT_DATE()
),

historical_baseline AS (
    -- Moving average sur les 7 derniers jours (excluant aujourd'hui)
    SELECT
        'fct_orders' AS mart_name,
        AVG(daily_count) AS avg_daily_count,
        STDDEV(daily_count) AS stddev_daily_count
    FROM (
        SELECT
            DATE(loaded_at) AS load_date,
            COUNT(*) AS daily_count
        FROM {{ database }}.MRT.fct_orders
        WHERE DATE(loaded_at) BETWEEN DATEADD(day, -7, CURRENT_DATE())
                                  AND DATEADD(day, -1, CURRENT_DATE())
        GROUP BY DATE(loaded_at)
    )

    UNION ALL

    SELECT
        'fct_payments',
        AVG(daily_count),
        STDDEV(daily_count)
    FROM (
        SELECT
            DATE(loaded_at) AS load_date,
            COUNT(*) AS daily_count
        FROM {{ database }}.MRT.fct_payments
        WHERE DATE(loaded_at) BETWEEN DATEADD(day, -7, CURRENT_DATE())
                                  AND DATEADD(day, -1, CURRENT_DATE())
        GROUP BY DATE(loaded_at)
    )
)

SELECT
    today.mart_name,
    today.today_count,
    COALESCE(baseline.avg_daily_count, 0) AS baseline_avg,
    COALESCE(baseline.stddev_daily_count, 0) AS baseline_stddev,
    CASE
        WHEN COALESCE(baseline.avg_daily_count, 0) = 0 THEN 0
        ELSE (today.today_count - baseline.avg_daily_count) / baseline.avg_daily_count
    END AS pct_deviation,
    CASE
        -- Premier jour : pas de baseline, pas de check
        WHEN COALESCE(baseline.avg_daily_count, 0) = 0 THEN 'PASS_NO_BASELINE'
        -- Drop > 50% : alerte
        WHEN today.today_count < baseline.avg_daily_count * 0.5 THEN 'FAIL_DROP'
        -- Spike > 200% : alerte (peut indiquer un duplicate)
        WHEN today.today_count > baseline.avg_daily_count * 3 THEN 'FAIL_SPIKE'
        ELSE 'PASS'
    END AS smoke_test_status
FROM today_counts AS today
LEFT JOIN historical_baseline AS baseline
    ON today.mart_name = baseline.mart_name
ORDER BY today.mart_name
