{# ===========================================================================
   Macro : get_active_records
   ===========================================================================
   Helper pour pull seulement les versions actives d'un snapshot SCD2.

   Usage :
     SELECT * FROM {{ get_active_records('snap_users') }}

   Équivalent à :
     SELECT * FROM {{ ref('snap_users') }}
     WHERE dbt_valid_to = '9999-12-31' OR dbt_valid_to IS NULL
   =========================================================================== #}

{% macro get_active_records(snapshot_name) %}
    (
        SELECT *
        FROM {{ ref(snapshot_name) }}
        WHERE dbt_valid_to = CAST('9999-12-31' AS TIMESTAMP_NTZ)
            OR dbt_valid_to IS NULL
    )
{% endmacro %}
