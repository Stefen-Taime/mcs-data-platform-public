{# ===========================================================================
   Macros : blue_green_swap, blue_green_create_target
   ===========================================================================
   Pattern blue-green deploy avec Snowflake zero-copy clone.

   Idée : on build dans MCS_PROD_DWH_BLUE (clone), tests passent, puis on swap
   atomiquement vers MCS_PROD_DWH. Si tests échouent → drop le BLUE, on garde
   PROD intact.

   Avantage vs naive build-then-test :
   - Pas de fenêtre où PROD est en état dégradé pendant le rebuild
   - Rollback gratuit (juste re-swap)
   - BI tools voient PROD en permanence sans interruption

   Pattern Vouch Engineering 2023, mis à jour pour Snowflake 2026.

   ⚠️ Utilisation manuelle pour ce POC. Pour automatiser intégralement, 
   un workflow GitHub Actions dédié orchestrerait :
   1. dbt build --target prod_blue (vers PROD_DWH_BLUE)
   2. Smoke tests sur PROD_DWH_BLUE
   3. Si OK : run-operation blue_green_swap
   4. Si KO : run-operation blue_green_drop_blue
   =========================================================================== #}


{# ----------------------------------------------------------------------- #}
{# blue_green_create_target : crée la database BLUE comme clone de PROD     #}
{# ----------------------------------------------------------------------- #}
{% macro blue_green_create_target(prod_db='MCS_PROD_DWH', blue_db='MCS_PROD_DWH_BLUE') %}

    {% set sql %}
        -- Drop l'ancienne BLUE si elle existe (depuis un deploy précédent)
        DROP DATABASE IF EXISTS {{ blue_db }};

        -- Zero-copy clone : instantané, pas de coût compute
        CREATE DATABASE {{ blue_db }} CLONE {{ prod_db }};

        -- Grants : le rôle MCS_DBT_TRANSFORMER doit pouvoir build dans BLUE
        GRANT USAGE ON DATABASE {{ blue_db }} TO ROLE MCS_DBT_TRANSFORMER;
        GRANT USAGE ON ALL SCHEMAS IN DATABASE {{ blue_db }} TO ROLE MCS_DBT_TRANSFORMER;
        GRANT MODIFY ON ALL SCHEMAS IN DATABASE {{ blue_db }} TO ROLE MCS_DBT_TRANSFORMER;
        GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE
            ON ALL TABLES IN DATABASE {{ blue_db }}
            TO ROLE MCS_DBT_TRANSFORMER;
    {% endset %}

    {% do log("Creating blue database: " ~ blue_db ~ " from clone of " ~ prod_db, info=True) %}
    {% do run_query(sql) %}
    {% do log("✅ Blue database ready", info=True) %}

{% endmacro %}


{# ----------------------------------------------------------------------- #}
{# blue_green_swap : swap atomique BLUE ↔ PROD                              #}
{# ----------------------------------------------------------------------- #}
{# Snowflake supporte ALTER DATABASE ... SWAP WITH qui est atomique.        #}
{# Au moment du swap, les BI tools query PROD voient instantanément la      #}
{# nouvelle version. Pas de downtime.                                       #}
{# ----------------------------------------------------------------------- #}
{% macro blue_green_swap(prod_db='MCS_PROD_DWH', blue_db='MCS_PROD_DWH_BLUE') %}

    {% set swap_sql %}
        ALTER DATABASE {{ prod_db }} SWAP WITH {{ blue_db }};
    {% endset %}

    {% do log("⚡ Atomic swap : " ~ blue_db ~ " ↔ " ~ prod_db, info=True) %}
    {% do run_query(swap_sql) %}
    {% do log("✅ Swap complete. " ~ prod_db ~ " is now serving the new version.", info=True) %}

    {# Note : après le swap, l'ancienne PROD est dans BLUE database.       #}
    {# On peut soit la garder pour rollback rapide, soit la drop.          #}
    {# Recommandation : garder pendant 24h pour un rollback potentiel.     #}

{% endmacro %}


{# ----------------------------------------------------------------------- #}
{# blue_green_rollback : revert au état pré-swap (nécessite blue_db existante) #}
{# ----------------------------------------------------------------------- #}
{% macro blue_green_rollback(prod_db='MCS_PROD_DWH', blue_db='MCS_PROD_DWH_BLUE') %}

    {% set check_sql %}
        SELECT COUNT(*) FROM SNOWFLAKE.INFORMATION_SCHEMA.DATABASES
        WHERE database_name = '{{ blue_db | upper }}'
    {% endset %}

    {% set result = run_query(check_sql) %}

    {% if execute %}
        {% set blue_exists = result.columns[0].values()[0] > 0 %}

        {% if not blue_exists %}
            {% do exceptions.raise_compiler_error(
                blue_db ~ " does not exist. Cannot rollback. "
                ~ "Vérifie qu'on est dans la fenêtre de 24h post-deploy."
            ) %}
        {% endif %}

        {% set rollback_sql %}
            ALTER DATABASE {{ prod_db }} SWAP WITH {{ blue_db }};
        {% endset %}

        {% do log("🔄 ROLLBACK : reverting " ~ prod_db ~ " to previous version", info=True) %}
        {% do run_query(rollback_sql) %}
        {% do log("✅ Rollback complete", info=True) %}
    {% endif %}

{% endmacro %}


{# ----------------------------------------------------------------------- #}
{# blue_green_drop_blue : nettoie la database BLUE après période de safety  #}
{# ----------------------------------------------------------------------- #}
{% macro blue_green_drop_blue(blue_db='MCS_PROD_DWH_BLUE') %}

    {% set drop_sql %}
        DROP DATABASE IF EXISTS {{ blue_db }};
    {% endset %}

    {% do log("🗑️  Dropping BLUE database (cleanup)", info=True) %}
    {% do run_query(drop_sql) %}
    {% do log("✅ BLUE database dropped", info=True) %}

{% endmacro %}
