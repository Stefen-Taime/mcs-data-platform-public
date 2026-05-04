{{
    config(
        materialized='table',
        tags=['marts', 'core', 'dim'],
        unique_key='company_sk'
    )
}}

-- =============================================================================
-- Dimension : dim_companies (SCD Type 2)
-- =============================================================================

WITH snapshot_data AS (
    SELECT *
    FROM {{ ref('snap_companies') }}
),

final AS (
    SELECT
        -- Surrogate key
        {{ dbt_utils.generate_surrogate_key([
            'company_id',
            'dbt_valid_from'
        ]) }}                                                       AS company_sk,

        -- Business key
        company_id,

        -- Attributs SCD2
        company_name,
        industry,
        company_size_band,
        website,
        contact_email,
        phone_number,
        address_street,
        address_city,
        address_state,
        address_zip_code,
        address_country,
        annual_revenue,
        founded_year,

        -- Calculs business
        DATEDIFF('year', DATE_FROM_PARTS(founded_year, 1, 1), CURRENT_DATE())
                                                                    AS company_age_years,

        CASE
            WHEN annual_revenue < 1000000           THEN 'startup'
            WHEN annual_revenue < 10000000          THEN 'small'
            WHEN annual_revenue < 100000000         THEN 'medium'
            WHEN annual_revenue < 1000000000        THEN 'large'
            ELSE 'enterprise'
        END                                                         AS revenue_segment,

        -- Dates métier
        registered_at,

        -- SCD2 metadata
        dbt_valid_from                                              AS valid_from,
        dbt_valid_to                                                AS valid_to,

        CASE
            WHEN dbt_valid_to = CAST('9999-12-31' AS TIMESTAMP_NTZ)
                THEN TRUE
            ELSE FALSE
        END                                                         AS is_current,

        row_hash,
        dbt_updated_at,
        CURRENT_TIMESTAMP()                                         AS dim_loaded_at

    FROM snapshot_data
)

SELECT *
FROM final
