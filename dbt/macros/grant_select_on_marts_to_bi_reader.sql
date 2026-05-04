{# ===========================================================================
   Macro : grant_select_on_marts_to_bi_reader
   ===========================================================================
   Appelée via on-run-end dans dbt_project.yml.
   Grant SELECT au rôle BI sur tous les marts en prod.

   Note : avec les "future grants" configurés en Terraform, c'est largement
   redondant — mais c'est une ceinture-bretelle utile au cas où Terraform
   manquerait un edge case.
   =========================================================================== #}

{% macro grant_select_on_marts_to_bi_reader() %}

    {%- if target.name == 'prod' -%}

        {% set sql %}
            GRANT SELECT ON ALL TABLES IN SCHEMA
                {{ target.database }}.MRT
            TO ROLE MCS_BI_READER;

            GRANT SELECT ON ALL VIEWS IN SCHEMA
                {{ target.database }}.MRT
            TO ROLE MCS_BI_READER;
        {% endset %}

        {% do log("Granting SELECT on marts to MCS_BI_READER", info=True) %}
        {% do run_query(sql) %}

    {%- endif -%}

{% endmacro %}
