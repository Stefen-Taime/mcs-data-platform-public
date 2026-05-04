{# ===========================================================================
   Macro : generate_schema_name
   ===========================================================================
   Override du comportement par défaut de dbt qui concatène
   target_schema + custom_schema (ex: dbt_dev_STG).

   Notre comportement :
   - DEV : <target_schema>_<USER>__<custom_schema>
     ex: target=dev, schema=DBT_DEV, custom=STG, USER=staime
         → DBT_DEV_STAIME__STG
     Permet à plusieurs devs de travailler en parallèle sans collision.

   - CI : <target_schema>__<custom_schema>
     ex: target=ci, schema=DBT_PR_42, custom=STG
         → DBT_PR_42__STG
     Schéma éphémère par PR.

   - QA / PROD : <custom_schema> tel quel (LND, RAW, STG, INT, MRT)
     ex: target=prod, custom=STG → STG
     Pas de préfixe, schémas identiques entre QA et PROD pour portabilité.

   Sources :
   - https://docs.getdbt.com/docs/build/custom-schemas
   - https://www.paradime.io/blog/the-complete-guide-to-dbt-schema-configuration
   =========================================================================== #}

{% macro generate_schema_name(custom_schema_name, node) -%}

    {%- set default_schema = target.schema -%}

    {%- if target.name in ['prod', 'qa'] -%}
        {#- En prod/qa : on utilise SEULEMENT le custom_schema (LND, RAW, STG, INT, MRT)
            sans préfixe. Permet aux schemas d'être identiques entre QA et PROD. -#}
        {%- if custom_schema_name is none -%}
            {{ default_schema | trim | upper }}
        {%- else -%}
            {{ custom_schema_name | trim | upper }}
        {%- endif -%}

    {%- elif target.name == 'ci' -%}
        {#- En CI : <DBT_PR_N>__<custom_schema>
            ex: DBT_PR_42__STG, DBT_PR_42__INT, etc. -#}
        {%- if custom_schema_name is none -%}
            {{ default_schema | trim | upper }}
        {%- else -%}
            {{ default_schema | trim | upper }}__{{ custom_schema_name | trim | upper }}
        {%- endif -%}

    {%- else -%}
        {#- En DEV : <DBT_DEV>_<USER>__<custom_schema>
            ex: DBT_DEV_STAIME__STG
            Le username vient de la variable d'env USER ou DBT_USER -#}
        {%- set username = env_var('DBT_USER', env_var('USER', 'unknown')) | upper -%}
        {%- if custom_schema_name is none -%}
            {{ default_schema | trim | upper }}_{{ username }}
        {%- else -%}
            {{ default_schema | trim | upper }}_{{ username }}__{{ custom_schema_name | trim | upper }}
        {%- endif -%}

    {%- endif -%}

{%- endmacro %}
