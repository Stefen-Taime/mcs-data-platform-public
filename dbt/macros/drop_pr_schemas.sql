{# ===========================================================================
   Macros : drop_pr_schemas, drop_stale_pr_schemas
   ===========================================================================
   Utilitaires pour le cleanup des schemas éphémères créés par le Slim CI.

   Usage :
     dbt run-operation drop_pr_schemas \
        --args "{database: MCS_QA_DWH, pr_number: '42'}"

     dbt run-operation drop_stale_pr_schemas \
        --args "{database: MCS_QA_DWH, max_age_days: 7}"

   Pattern de nommage des schemas : DBT_PR_<NUMBER>__<LAYER>
   Exemples : DBT_PR_42__STG, DBT_PR_42__INT, DBT_PR_42__MRT
   =========================================================================== #}

{# ----------------------------------------------------------------------- #}
{# Drop tous les schemas pour un PR number donné                            #}
{# ----------------------------------------------------------------------- #}
{% macro drop_pr_schemas(database, pr_number) %}

    {%- set find_schemas_query -%}
        SELECT schema_name
        FROM {{ database }}.INFORMATION_SCHEMA.SCHEMATA
        WHERE schema_name LIKE 'DBT_PR_{{ pr_number }}\\_\\_%' ESCAPE '\\'
            OR schema_name = 'DBT_PR_{{ pr_number }}'
    {%- endset -%}

    {% set results = run_query(find_schemas_query) %}

    {% if execute %}
        {% set schemas_to_drop = results.columns[0].values() %}

        {% if schemas_to_drop | length == 0 %}
            {% do log("No schemas to drop for PR " ~ pr_number, info=True) %}
        {% else %}
            {% do log("Dropping " ~ schemas_to_drop | length ~ " schema(s) for PR " ~ pr_number, info=True) %}

            {% for schema in schemas_to_drop %}
                {% set drop_sql %}
                    DROP SCHEMA IF EXISTS {{ database }}.{{ schema }} CASCADE
                {% endset %}
                {% do log("  → DROP " ~ database ~ "." ~ schema, info=True) %}
                {% do run_query(drop_sql) %}
            {% endfor %}

            {% do log("✅ Cleanup complete for PR " ~ pr_number, info=True) %}
        {% endif %}
    {% endif %}

{% endmacro %}


{# ----------------------------------------------------------------------- #}
{# Drop tous les schemas DBT_PR_* plus vieux que max_age_days                #}
{# Filet de sécurité nightly pour catch les leaks                           #}
{# ----------------------------------------------------------------------- #}
{% macro drop_stale_pr_schemas(database, max_age_days=7) %}

    {%- set find_stale_query -%}
        SELECT schema_name
        FROM {{ database }}.INFORMATION_SCHEMA.SCHEMATA
        WHERE schema_name LIKE 'DBT_PR_%'
            AND created < DATEADD(day, -{{ max_age_days }}, CURRENT_TIMESTAMP())
    {%- endset -%}

    {% set results = run_query(find_stale_query) %}

    {% if execute %}
        {% set schemas_to_drop = results.columns[0].values() %}

        {% if schemas_to_drop | length == 0 %}
            {% do log("No stale PR schemas to drop (max_age=" ~ max_age_days ~ "d)", info=True) %}
        {% else %}
            {% do log("Found " ~ schemas_to_drop | length ~ " stale PR schemas (older than " ~ max_age_days ~ "d)", info=True) %}

            {% for schema in schemas_to_drop %}
                {% set drop_sql %}
                    DROP SCHEMA IF EXISTS {{ database }}.{{ schema }} CASCADE
                {% endset %}
                {% do log("  → DROP " ~ database ~ "." ~ schema, info=True) %}
                {% do run_query(drop_sql) %}
            {% endfor %}

            {% do log("✅ Stale cleanup complete", info=True) %}
        {% endif %}
    {% endif %}

{% endmacro %}
