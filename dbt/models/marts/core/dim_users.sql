{{
    config(
        materialized='table',
        tags=['marts', 'core', 'dim'],
        unique_key='user_sk'
    )
}}

-- =============================================================================
-- Dimension : dim_users (SCD Type 2)
-- =============================================================================
-- Source : snap_users (historique versionné par dbt snapshot)
-- Enrichissement : current company depuis int_users__current_with_company
--
-- Modélisation Kimball SCD2 :
-- - user_sk : surrogate key (1 par version du user)
-- - user_id : business key (stable, 1 par user unique)
-- - is_current : flag boolean pour filtrer rapidement les versions actuelles
-- - valid_from / valid_to : période de validité de la version
--
-- Pour query "users actuels seulement" : WHERE is_current
-- Pour query historique "users à une date donnée" : WHERE :as_of_date BETWEEN valid_from AND valid_to
-- =============================================================================

WITH snapshot_data AS (
    SELECT *
    FROM {{ ref('snap_users') }}
),

current_enrichment AS (
    SELECT
        user_id,
        primary_company_id,
        primary_company_name,
        primary_company_industry,
        primary_company_size_band,
        customer_type
    FROM {{ ref('int_users__current_with_company') }}
),

final AS (
    SELECT
        -- Surrogate key (unique par version)
        {{ dbt_utils.generate_surrogate_key([
            'snapshot_data.user_id',
            'snapshot_data.dbt_valid_from'
        ]) }}                                                       AS user_sk,

        -- Business key (stable cross-versions)
        snapshot_data.user_id                                       AS user_id,

        -- Attributs SCD2 (changent dans le temps)
        snapshot_data.email,
        snapshot_data.first_name,
        snapshot_data.last_name,
        TRIM(snapshot_data.first_name || ' ' || snapshot_data.last_name)
                                                                    AS full_name,
        snapshot_data.gender,
        snapshot_data.phone_number,
        snapshot_data.address_street,
        snapshot_data.address_city,
        snapshot_data.address_state,
        snapshot_data.address_zip_code,
        snapshot_data.address_country,
        snapshot_data.birth_date,

        -- Calculé : âge à la date de validité (utile pour les analyses cohort)
        DATEDIFF('year', snapshot_data.birth_date, snapshot_data.dbt_valid_from)
                                                                    AS age_at_version,

        -- Enrichissement actuel (NE change PAS avec les versions, c'est le current)
        -- Note : le pattern Kimball pur stockerait ces colonnes dans snapshot aussi.
        -- Choix POC : on accepte la simplification, current company seulement.
        current_enrichment.customer_type,
        current_enrichment.primary_company_id,
        current_enrichment.primary_company_name,
        current_enrichment.primary_company_industry,
        current_enrichment.primary_company_size_band,

        -- Dates métier
        snapshot_data.registered_at,

        -- Métadonnées SCD2
        snapshot_data.dbt_valid_from                                AS valid_from,
        snapshot_data.dbt_valid_to                                  AS valid_to,

        -- Flag is_current : utilisé par les BI tools pour filtrer
        -- (dbt_valid_to_current = '9999-12-31' pour les versions actuelles)
        CASE
            WHEN snapshot_data.dbt_valid_to = CAST('9999-12-31' AS TIMESTAMP_NTZ)
                THEN TRUE
            ELSE FALSE
        END                                                         AS is_current,

        -- Hash pour change detection en aval
        snapshot_data.row_hash,

        -- Audit
        snapshot_data.dbt_updated_at                                AS dbt_updated_at,
        CURRENT_TIMESTAMP()::TIMESTAMP_NTZ                             AS dim_loaded_at

    FROM snapshot_data
    LEFT JOIN current_enrichment
        ON snapshot_data.user_id = current_enrichment.user_id
)

SELECT *
FROM final
