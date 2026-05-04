{{
    config(
        materialized='ephemeral',
        tags=['intermediate', 'orders']
    )
}}

-- =============================================================================
-- Intermediate : orders enrichis avec leurs paiements
-- =============================================================================
-- Use case : pour fct_orders, on veut savoir si chaque order a été payée,
-- combien, avec quelle méthode, et si elle a été remboursée.
--
-- Pattern : "wide enrichment" — on agrège les payments par order pour avoir
-- 1 row par order avec les totaux financiers.
--
-- Note : 1 order peut avoir plusieurs payments (paiement initial + refund),
-- donc on aggregate ici pour collapser à 1 row par order_id.
-- =============================================================================

WITH orders AS (
    SELECT *
    FROM {{ ref('stg_commerce__orders') }}
),

payments AS (
    SELECT *
    FROM {{ ref('stg_stripe__payments') }}
),

payments_aggregated AS (
    SELECT
        order_id,

        -- Compteurs
        COUNT(*)                                            AS payment_attempts,
        COUNT_IF(payment_status = 'succeeded')              AS successful_payments,
        COUNT_IF(payment_status = 'failed')                 AS failed_payments,
        COUNT_IF(is_refunded)                               AS refund_count,

        -- Montants (en cents, on est cohérent avec stripe)
        SUM(IFF(payment_status = 'succeeded', amount_cents, 0))             AS gross_amount_cents,
        SUM(IFF(payment_status = 'succeeded', fee_cents, 0))                AS total_fees_cents,
        SUM(IFF(payment_status = 'succeeded', net_amount_cents, 0))         AS net_amount_cents,
        SUM(IFF(is_refunded, refund_amount_cents, 0))                       AS total_refunded_cents,

        -- Premier et dernier paiement
        MIN(IFF(payment_status = 'succeeded', paid_at, NULL))               AS first_paid_at,
        MAX(IFF(payment_status = 'succeeded', paid_at, NULL))               AS last_paid_at,

        -- Méthodes uniques utilisées (LISTAGG = string concat distinct)
        LISTAGG(DISTINCT payment_method, ',')
            WITHIN GROUP (ORDER BY payment_method)                          AS payment_methods_used,

        -- Flag : la order a-t-elle été entièrement payée ?
        BOOLOR_AGG(payment_status = 'succeeded')                            AS is_paid,
        BOOLOR_AGG(is_refunded)                                             AS has_refund

    FROM payments
    GROUP BY order_id
),

joined AS (
    SELECT
        -- IDs
        orders.order_id,
        orders.customer_id,
        orders.company_id,

        -- Order details
        orders.product_name,
        orders.product_category,
        orders.product_sku,
        orders.quantity,
        orders.unit_price_cents,
        orders.total_amount_cents       AS order_amount_cents,
        orders.currency_code,
        orders.order_status,

        -- Order timeline
        orders.ordered_at,
        orders.shipped_at,
        orders.delivered_at,

        -- Payment aggregations (NULLs deviennent 0 si pas de payment)
        COALESCE(payments_aggregated.payment_attempts, 0)       AS payment_attempts,
        COALESCE(payments_aggregated.successful_payments, 0)    AS successful_payments,
        COALESCE(payments_aggregated.failed_payments, 0)        AS failed_payments,
        COALESCE(payments_aggregated.refund_count, 0)           AS refund_count,
        COALESCE(payments_aggregated.gross_amount_cents, 0)     AS gross_paid_cents,
        COALESCE(payments_aggregated.total_fees_cents, 0)       AS payment_fees_cents,
        COALESCE(payments_aggregated.net_amount_cents, 0)       AS net_paid_cents,
        COALESCE(payments_aggregated.total_refunded_cents, 0)   AS total_refunded_cents,
        payments_aggregated.first_paid_at,
        payments_aggregated.last_paid_at,
        payments_aggregated.payment_methods_used,
        COALESCE(payments_aggregated.is_paid, FALSE)            AS is_paid,
        COALESCE(payments_aggregated.has_refund, FALSE)         AS has_refund,

        -- Flags dérivés
        CASE
            WHEN orders.order_status = 'cancelled'                                  THEN 'cancelled'
            WHEN payments_aggregated.is_paid IS NULL OR NOT payments_aggregated.is_paid THEN 'unpaid'
            WHEN payments_aggregated.has_refund                                     THEN 'refunded'
            WHEN orders.order_status = 'delivered'                                  THEN 'completed'
            ELSE 'in_progress'
        END                                                                         AS order_lifecycle_status,

        -- Métadonnées
        orders.ingested_at

    FROM orders
    LEFT JOIN payments_aggregated
        ON orders.order_id = payments_aggregated.order_id
)

SELECT *
FROM joined
