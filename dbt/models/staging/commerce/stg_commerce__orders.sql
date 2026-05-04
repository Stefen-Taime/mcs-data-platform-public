{{
    config(
        materialized='view',
        tags=['staging', 'commerce']
    )
}}

-- =============================================================================
-- Staging : commerce orders
-- =============================================================================
-- Source : CSV Iceberg table dans RAW.COMMERCE
-- =============================================================================

WITH source AS (
    SELECT *
    FROM {{ source('raw_commerce', 'COMMERCE') }}
),

renamed AS (
    SELECT
        -- Identifiants
        order_id::VARCHAR                       AS order_id,
        customer_id::VARCHAR                    AS customer_id,
        company_id::VARCHAR                     AS company_id,  -- B2B orders

        -- Champs métier
        product_name::VARCHAR                   AS product_name,
        product_category::VARCHAR               AS product_category,
        product_sku::VARCHAR                    AS product_sku,
        quantity::NUMBER(10, 0)                 AS quantity,

        -- Prix (en cents pour cohérence avec stripe)
        unit_price_cents::NUMBER(38, 0)         AS unit_price_cents,
        total_amount_cents::NUMBER(38, 0)       AS total_amount_cents,
        currency_code::VARCHAR                  AS currency_code,

        -- Status
        order_status::VARCHAR                   AS order_status,

        -- Dates
        TRY_TO_TIMESTAMP(order_date::VARCHAR)   AS ordered_at,
        TRY_TO_TIMESTAMP(shipped_date::VARCHAR) AS shipped_at,
        TRY_TO_TIMESTAMP(delivered_date::VARCHAR) AS delivered_at,

        -- Métadonnées
        dt_current_timestamp                    AS ingested_at

    FROM source
)

SELECT *
FROM renamed
WHERE order_id IS NOT NULL
