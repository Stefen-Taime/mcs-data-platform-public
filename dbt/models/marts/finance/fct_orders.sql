{{
    config(
        materialized='incremental',
        unique_key='order_id',
        incremental_strategy='merge',
        on_schema_change='append_new_columns',
        cluster_by=['order_date', 'customer_id'],
        tags=['marts', 'finance', 'fct']
    )
}}

-- =============================================================================
-- Fact : fct_orders
-- =============================================================================
-- Grain : 1 row = 1 order (en utilisant order_id comme PK).
-- Strategy : incremental merge — on update les rows existantes (status changes,
-- delivered_at qui se met à jour) et on insert les nouvelles.
--
-- Note Kimball : on utilise les SK des dimensions (user_sk, company_sk) en plus
-- des business keys, pour permettre les joins SCD2 (point-in-time analysis).
--
-- Pattern :
-- - Premier run : full build de toutes les rows
-- - Runs suivants : seulement les rows ingérées depuis le dernier max(ingested_at)
-- =============================================================================

WITH orders_enriched AS (
    SELECT *
    FROM {{ ref('int_orders__with_payments') }}

    {% if is_incremental() %}
    -- Filtre incremental : seulement les orders nouvelles ou updatées depuis le dernier run.
    -- On utilise ingested_at parce que :
    --   1. Les sources GitHub n'ont pas d'updated_at fiable
    --   2. Une order qui change de status sera ré-ingérée dans la couche RAW
    -- Buffer de 1h pour gérer les late-arriving data.
    WHERE ingested_at >= (
        SELECT DATEADD('hour', -1, MAX(loaded_at))
        FROM {{ this }}
    )
    {% endif %}
),

dim_users_current AS (
    SELECT
        user_id,
        user_sk
    FROM {{ ref('dim_users') }}
    WHERE is_current
),

dim_companies_current AS (
    SELECT
        company_id,
        company_sk
    FROM {{ ref('dim_companies') }}
    WHERE is_current
),

final AS (
    SELECT
        -- Business key (PK technique de la fact)
        orders.order_id,

        -- Foreign keys vers dimensions (SK pour SCD2 capability)
        dim_users_current.user_sk                   AS customer_sk,
        dim_companies_current.company_sk            AS company_sk,

        -- Foreign keys business (lisibles, debuggable)
        orders.customer_id,
        orders.company_id,

        -- Attributs de l'order
        orders.product_name,
        orders.product_category,
        orders.product_sku,
        orders.quantity,

        -- Mesures monétaires (en cents pour cohérence)
        orders.unit_price_cents,
        orders.order_amount_cents,

        -- Conversions en dollars pour la BI (facilité de lecture)
        {{ cents_to_dollars('orders.unit_price_cents') }}     AS unit_price_dollars,
        {{ cents_to_dollars('orders.order_amount_cents') }}   AS order_amount_dollars,

        orders.currency_code,

        -- Mesures liées aux paiements
        orders.payment_attempts,
        orders.successful_payments,
        orders.failed_payments,
        orders.refund_count,
        orders.gross_paid_cents,
        orders.payment_fees_cents,
        orders.net_paid_cents,
        orders.total_refunded_cents,

        {{ cents_to_dollars('orders.gross_paid_cents') }}     AS gross_paid_dollars,
        {{ cents_to_dollars('orders.net_paid_cents') }}       AS net_paid_dollars,
        {{ cents_to_dollars('orders.total_refunded_cents') }} AS total_refunded_dollars,

        orders.payment_methods_used,
        orders.is_paid,
        orders.has_refund,

        -- Status
        orders.order_status,
        orders.order_lifecycle_status,

        -- Timeline (très important pour les fact tables)
        orders.ordered_at,
        DATE(orders.ordered_at)                     AS order_date,
        orders.shipped_at,
        orders.delivered_at,
        orders.first_paid_at,
        orders.last_paid_at,

        -- Lead times calculés
        DATEDIFF('day', orders.ordered_at, orders.shipped_at)
                                                    AS days_to_ship,
        DATEDIFF('day', orders.shipped_at, orders.delivered_at)
                                                    AS days_to_deliver,
        DATEDIFF('day', orders.ordered_at, orders.last_paid_at)
                                                    AS days_to_payment,

        -- Audit
        orders.ingested_at,
        CURRENT_TIMESTAMP()                         AS loaded_at

    FROM orders_enriched AS orders
    LEFT JOIN dim_users_current
        ON orders.customer_id = dim_users_current.user_id
    LEFT JOIN dim_companies_current
        ON orders.company_id = dim_companies_current.company_id
)

SELECT *
FROM final
