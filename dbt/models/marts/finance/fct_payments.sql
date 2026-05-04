{{
    config(
        materialized='incremental',
        unique_key='payment_id',
        incremental_strategy='merge',
        on_schema_change='append_new_columns',
        cluster_by=['paid_date', 'order_id'],
        tags=['marts', 'finance', 'fct']
    )
}}

-- =============================================================================
-- Fact : fct_payments
-- =============================================================================
-- Grain : 1 row = 1 payment (transaction Stripe).
-- Une order peut avoir plusieurs payments (paiement initial + refunds).
--
-- Strategy : incremental merge sur payment_id.
-- =============================================================================

WITH payments AS (
    SELECT *
    FROM {{ ref('stg_stripe__payments') }}

    {% if is_incremental() %}
    WHERE ingested_at >= (
        SELECT DATEADD('hour', -1, MAX(loaded_at))
        FROM {{ this }}
    )
    {% endif %}
),

orders AS (
    SELECT
        order_id,
        customer_id,
        company_id
    FROM {{ ref('stg_commerce__orders') }}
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
        -- PK
        payments.payment_id,

        -- FKs business
        payments.order_id,
        orders.customer_id,
        orders.company_id,

        -- FKs vers dimensions (current view)
        dim_users_current.user_sk                   AS customer_sk,
        dim_companies_current.company_sk            AS company_sk,

        -- Mesures (cents canonical, dollars pour BI)
        payments.amount_cents,
        payments.amount_dollars,
        payments.fee_cents,
        payments.fee_dollars,
        payments.net_amount_cents,
        payments.net_amount_dollars,
        payments.refund_amount_cents,
        {{ cents_to_dollars('payments.refund_amount_cents') }}      AS refund_amount_dollars,

        payments.currency_code,

        -- Status & method
        payments.payment_status,
        payments.payment_method,
        payments.card_brand,
        -- Note : on NE PROPAGE PAS card_last4 (PII) dans le mart.
        -- Si besoin pour debug, joindre stg_stripe__payments avec un rôle élevé.

        payments.is_refunded,

        -- Timestamps
        payments.paid_at,
        DATE(payments.paid_at)                      AS paid_date,
        payments.refunded_at,

        -- Lead time : entre paiement et refund
        DATEDIFF('day', payments.paid_at, payments.refunded_at)
                                                    AS days_to_refund,

        -- Flags business
        CASE
            WHEN payments.payment_status = 'succeeded' AND NOT payments.is_refunded THEN 'revenue'
            WHEN payments.payment_status = 'succeeded' AND payments.is_refunded     THEN 'refund'
            WHEN payments.payment_status = 'failed'                                 THEN 'failed_attempt'
            ELSE 'pending'
        END                                         AS revenue_classification,

        -- Audit
        payments.ingested_at,
        CURRENT_TIMESTAMP()                         AS loaded_at

    FROM payments
    LEFT JOIN orders
        ON payments.order_id = orders.order_id
    LEFT JOIN dim_users_current
        ON orders.customer_id = dim_users_current.user_id
    LEFT JOIN dim_companies_current
        ON orders.company_id = dim_companies_current.company_id
)

SELECT *
FROM final
