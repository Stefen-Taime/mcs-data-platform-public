{{
    config(
        materialized='table',
        tags=['marts', 'finance', 'company'],
        cluster_by=['revenue_month']
    )
}}

-- =============================================================================
-- Mart : mart_company_revenue_monthly
-- =============================================================================
-- Grain : 1 row = 1 (company, month).
--
-- Objectif BI :
-- Vue agrégée mensuelle du revenu par société pour les dashboards finance :
-- - Volume d'orders payées par mois
-- - Revenu net cumulé par société sur le mois
-- - AOV mensuel
--
-- Sources : fct_orders (filtrées sur is_paid) + dim_companies (current).
-- Consommé par : dashboards Finance, suivi MRR par compte B2B.
-- =============================================================================

WITH paid_orders AS (
    SELECT
        company_id,
        order_id,
        DATE_TRUNC('month', order_date) AS revenue_month,
        net_paid_dollars
    FROM {{ ref('fct_orders') }}
    WHERE
        is_paid
        AND company_id IS NOT NULL
),

companies AS (
    SELECT
        company_sk,
        company_id,
        company_name
    FROM {{ ref('dim_companies') }}
    WHERE is_current
),

monthly_agg AS (
    SELECT
        company_id,
        revenue_month,
        COUNT(DISTINCT order_id) AS paid_orders_count,
        SUM(net_paid_dollars) AS net_revenue_dollars,
        AVG(net_paid_dollars) AS avg_order_value_dollars
    FROM paid_orders
    GROUP BY company_id, revenue_month
),

final AS (
    SELECT
        c.company_sk,
        c.company_id,
        c.company_name,
        m.revenue_month,
        m.paid_orders_count,
        m.net_revenue_dollars,
        m.avg_order_value_dollars,
        CURRENT_TIMESTAMP() AS loaded_at
    FROM monthly_agg AS m
    INNER JOIN companies AS c
        ON m.company_id = c.company_id
)

SELECT *
FROM final
