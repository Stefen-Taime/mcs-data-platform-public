{{
    config(
        materialized='table',
        tags=['marts', 'finance', 'customer'],
        cluster_by=['first_order_date']
    )
}}

-- =============================================================================
-- Mart : mart_customer_orders_summary
-- =============================================================================
-- Grain : 1 row = 1 customer (current version uniquement).
--
-- Objectif BI :
-- Vue agrégée "lifetime" par customer pour les analyses CRM / segmentation :
-- - Volume d'orders et revenus cumulés
-- - Premier / dernier order
-- - Statut (active / churned) basé sur l'activité récente
--
-- Sources : dim_users (current) + fct_orders
-- Consommé par : dashboards Customer 360, alertes churn
-- =============================================================================

WITH customers AS (
    SELECT
        user_sk,
        user_id,
        first_name,
        last_name,
        TRIM(COALESCE(first_name, '') || ' ' || COALESCE(last_name, ''))    AS full_name,
        email,
        primary_company_id      AS company_id,
        primary_company_name    AS company_name,
        address_country         AS country_code,
        registered_at           AS customer_created_at
    FROM {{ ref('dim_users') }}
    WHERE is_current
),

orders AS (
    SELECT
        customer_id,
        order_id,
        order_date,
        ordered_at,
        net_paid_dollars,
        is_paid,
        order_lifecycle_status
    FROM {{ ref('fct_orders') }}
),

orders_agg AS (
    SELECT
        customer_id,

        -- Volumes
        COUNT(DISTINCT order_id)                                AS total_orders,
        COUNT(DISTINCT CASE WHEN is_paid THEN order_id END)     AS paid_orders,
        COUNT(DISTINCT CASE
                WHEN order_lifecycle_status = 'cancelled'
                THEN order_id END)                              AS cancelled_orders,

        -- Revenus
        SUM(CASE WHEN is_paid THEN net_paid_dollars ELSE 0 END) AS lifetime_revenue_dollars,
        AVG(CASE WHEN is_paid THEN net_paid_dollars END)        AS avg_order_value_dollars,

        -- Timeline
        MIN(order_date)                                         AS first_order_date,
        MAX(order_date)                                         AS last_order_date,
        DATEDIFF('day', MIN(order_date), MAX(order_date))       AS active_days_span

    FROM orders
    GROUP BY customer_id
),

final AS (
    SELECT
        c.user_sk                                               AS customer_sk,
        c.user_id                                               AS customer_id,
        c.full_name,
        c.email,
        c.company_id,
        c.company_name,
        c.country_code,
        c.customer_created_at,

        COALESCE(o.total_orders, 0)                             AS total_orders,
        COALESCE(o.paid_orders, 0)                              AS paid_orders,
        COALESCE(o.cancelled_orders, 0)                         AS cancelled_orders,
        COALESCE(o.lifetime_revenue_dollars, 0)                 AS lifetime_revenue_dollars,
        o.avg_order_value_dollars,

        o.first_order_date,
        o.last_order_date,
        COALESCE(o.active_days_span, 0)                         AS active_days_span,

        -- Segmentation simple (à raffiner ensuite avec dbt semantic layer)
        CASE
            WHEN o.last_order_date IS NULL                                  THEN 'never_ordered'
            WHEN o.last_order_date >= DATEADD('day', -30, CURRENT_DATE())   THEN 'active'
            WHEN o.last_order_date >= DATEADD('day', -90, CURRENT_DATE())   THEN 'at_risk'
            ELSE 'churned'
        END                                                     AS customer_status,

        CURRENT_TIMESTAMP()                                     AS loaded_at

    FROM customers AS c
    LEFT JOIN orders_agg AS o
        ON c.user_id = o.customer_id
)

SELECT *
FROM final
