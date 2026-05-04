{{
    config(
        materialized='view',
        tags=['staging', 'user']
    )
}}

-- =============================================================================
-- Staging : users
-- =============================================================================
-- Source : JSON Iceberg table dans RAW.USER
-- Pattern : showcase de VARIANT parsing + LATERAL FLATTEN
-- Logic : rename, cast, cleanup. Pas de business logic ici.
-- =============================================================================

WITH source AS (
    SELECT *
    FROM {{ source('raw_user', 'USER') }}
),

renamed AS (
    SELECT
        -- Identifiants
        user_id::VARCHAR                                AS user_id,

        -- Champs simples (assuming JSON is parsed in `raw` VARIANT column)
        raw:email::VARCHAR                              AS email,
        raw:firstName::VARCHAR                          AS first_name,
        raw:lastName::VARCHAR                           AS last_name,
        raw:gender::VARCHAR                             AS gender,
        raw:phone::VARCHAR                              AS phone_number,

        -- Champs nested : address (objet imbriqué)
        raw:address.street::VARCHAR                     AS address_street,
        raw:address.city::VARCHAR                       AS address_city,
        raw:address.state::VARCHAR                      AS address_state,
        raw:address.zipCode::VARCHAR                    AS address_zip_code,
        raw:address.country::VARCHAR                    AS address_country,

        -- Date fields
        TRY_TO_TIMESTAMP(raw:registeredAt::VARCHAR)     AS registered_at,
        TRY_TO_DATE(raw:birthDate::VARCHAR)             AS birth_date,

        -- Garder l'ARRAY tags comme VARIANT pour FLATTEN dans intermediate si besoin
        raw:tags                                        AS tags_variant,

        -- Métadonnées d'ingestion (utiles pour debug + incremental)
        dt_current_timestamp                            AS ingested_at,

        -- Hash deterministe pour détecter les changements (utile pour SCD Type 2)
        {{ dbt_utils.generate_surrogate_key(['user_id', 'raw:email', 'raw:address.country']) }}
                                                        AS row_hash

    FROM source
)

SELECT *
FROM renamed
WHERE user_id IS NOT NULL
