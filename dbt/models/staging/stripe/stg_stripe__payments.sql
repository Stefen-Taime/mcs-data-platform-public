{{
    config(
        materialized='view',
        tags=['staging', 'stripe', 'payments']
    )
}}

-- =============================================================================
-- Staging : stripe payments
-- =============================================================================
-- Source : CSV Iceberg table dans RAW.STRIPE
-- Note : Stripe stocke les amounts en cents (best practice : pas de decimal)
-- =============================================================================

WITH source AS (
    SELECT *
    FROM {{ source('raw_stripe', 'STRIPE') }}
),

renamed AS (
    SELECT
        -- Identifiants
        payment_id::VARCHAR                         AS payment_id,
        order_id::VARCHAR                           AS order_id,

        -- Montants (en cents : INTEGER, pas FLOAT pour éviter les erreurs d'arrondi)
        amount::NUMBER(38, 0)                       AS amount_cents,
        {{ cents_to_dollars('amount') }}            AS amount_dollars,
        currency::VARCHAR                           AS currency_code,

        -- Frais Stripe
        fee::NUMBER(38, 0)                          AS fee_cents,
        {{ cents_to_dollars('fee') }}               AS fee_dollars,

        -- Net (après frais)
        (amount - fee)::NUMBER(38, 0)               AS net_amount_cents,
        {{ cents_to_dollars('amount - fee') }}      AS net_amount_dollars,

        -- Status & method
        payment_status::VARCHAR                     AS payment_status,
        payment_method::VARCHAR                     AS payment_method,
        card_brand::VARCHAR                         AS card_brand,
        card_last4::VARCHAR                         AS card_last4,

        -- Dates
        TRY_TO_TIMESTAMP(payment_date::VARCHAR)     AS paid_at,
        TRY_TO_TIMESTAMP(refund_date::VARCHAR)      AS refunded_at,

        -- Refund info
        is_refunded::BOOLEAN                        AS is_refunded,
        refund_amount::NUMBER(38, 0)                AS refund_amount_cents,

        -- Métadonnées
        dt_current_timestamp                        AS ingested_at

    FROM source
)

SELECT *
FROM renamed
WHERE payment_id IS NOT NULL
