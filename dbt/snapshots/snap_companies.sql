{# ===========================================================================
   Snapshot : snap_companies (SCD Type 2)
   ===========================================================================
   Tracke l'historique des changements sur les attributs companies.

   Use case business : si une company change d'industry ou de revenu annuel,
   on veut pouvoir attribuer correctement les orders historiques.
   =========================================================================== #}

{% snapshot snap_companies %}

    {{
        config(
            target_schema='SNAPSHOTS',
            unique_key='company_id',
            strategy='check',
            check_cols=[
                'company_name',
                'industry',
                'company_size_band',
                'annual_revenue',
                'website',
                'contact_email',
                'address_country',
            ],
            invalidate_hard_deletes=True,
            dbt_valid_to_current="cast('9999-12-31' as timestamp_ntz)"
        )
    }}

    SELECT
        company_id,
        company_name,
        industry,
        company_size_band,
        website,
        phone_number,
        contact_email,
        address_street,
        address_city,
        address_state,
        address_zip_code,
        address_country,
        annual_revenue,
        founded_year,
        registered_at,
        ingested_at,
        row_hash
    FROM {{ ref('stg_company__companies') }}

{% endsnapshot %}
