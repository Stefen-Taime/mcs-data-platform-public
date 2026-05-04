{{
    config(
        materialized='view',
        tags=['staging', 'company']
    )
}}

-- =============================================================================
-- Staging : companies
-- =============================================================================
-- Source : JSON Iceberg table dans RAW.COMPANY
-- =============================================================================

WITH source AS (
    SELECT *
    FROM {{ source('raw_company', 'COMPANY') }}
),

renamed AS (
    SELECT
        -- Identifiants
        company_id::VARCHAR                                 AS company_id,

        -- Champs simples
        raw:name::VARCHAR                                   AS company_name,
        raw:industry::VARCHAR                               AS industry,
        raw:size::VARCHAR                                   AS company_size_band,  -- ex: "1-10", "11-50"
        raw:website::VARCHAR                                AS website,
        raw:phone::VARCHAR                                  AS phone_number,
        raw:email::VARCHAR                                  AS contact_email,

        -- Address nested
        raw:address.street::VARCHAR                         AS address_street,
        raw:address.city::VARCHAR                           AS address_city,
        raw:address.state::VARCHAR                          AS address_state,
        raw:address.zipCode::VARCHAR                        AS address_zip_code,
        raw:address.country::VARCHAR                        AS address_country,

        -- Financial info
        raw:revenue::NUMBER(38, 2)                          AS annual_revenue,
        raw:foundedYear::NUMBER(4, 0)                       AS founded_year,

        -- Dates
        TRY_TO_TIMESTAMP(raw:registeredAt::VARCHAR)         AS registered_at,

        -- Métadonnées
        dt_current_timestamp                                AS ingested_at,

        -- Hash pour SCD2
        {{ dbt_utils.generate_surrogate_key(['company_id', 'raw:name', 'raw:industry']) }}
                                                            AS row_hash

    FROM source
)

SELECT *
FROM renamed
WHERE company_id IS NOT NULL
