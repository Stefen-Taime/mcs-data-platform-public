{# ===========================================================================
   Macro : generate_database_name
   ===========================================================================
   Override le comportement default-database de dbt pour permettre
   à un modèle de pointer vers une database différente selon le target.

   Comportement actuel : on respecte simplement le target.database
   (la database est déjà gérée par le profile dbt).

   Cette macro est ici pour future-proof : si un jour on veut isoler
   certains modèles dans une database séparée (ex: PII), on l'override ici.
   =========================================================================== #}

{% macro generate_database_name(custom_database_name=none, node=none) -%}
    {%- set default_database = target.database -%}
    {%- if custom_database_name is none -%}
        {{ default_database }}
    {%- else -%}
        {{ custom_database_name | trim | upper }}
    {%- endif -%}
{%- endmacro %}
