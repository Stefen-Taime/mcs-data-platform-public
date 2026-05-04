{# ===========================================================================
   Snapshot : snap_users (SCD Type 2)
   ===========================================================================
   Tracke l'historique complet des changements sur les attributs users.
   Stratégie : check (compare valeurs de colonnes critiques) — pas timestamp,
   parce que les sources GitHub n'ont pas d'updated_at fiable par row.

   Output : table dans schema SNAPSHOTS avec colonnes additionnelles dbt :
     - dbt_scd_id          (UUID unique par version)
     - dbt_updated_at      (timestamp de la version)
     - dbt_valid_from      (début de validité)
     - dbt_valid_to        (fin de validité, '9999-12-31' si actif)

   Run avec : dbt snapshot --target dev
   =========================================================================== #}

{% snapshot snap_users %}

    {{
        config(
            target_schema='SNAPSHOTS',
            unique_key='user_id',
            strategy='check',
            check_cols=[
                'email',
                'first_name',
                'last_name',
                'phone_number',
                'address_street',
                'address_city',
                'address_state',
                'address_zip_code',
                'address_country',
            ],
            invalidate_hard_deletes=True,
            dbt_valid_to_current="cast('9999-12-31' as timestamp_ntz)"
        )
    }}

    SELECT
        user_id,
        email,
        first_name,
        last_name,
        gender,
        phone_number,
        address_street,
        address_city,
        address_state,
        address_zip_code,
        address_country,
        registered_at,
        birth_date,
        ingested_at,
        row_hash
    FROM {{ ref('stg_user__users') }}

{% endsnapshot %}
