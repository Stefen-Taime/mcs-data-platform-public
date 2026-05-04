# =============================================================================
# Astro Runtime Dockerfile (Phase 6+)
# =============================================================================
# Pattern Cosmos best practice : dbt dans un virtualenv SÉPARÉ.
#
# Pourquoi : dbt-snowflake et Airflow ont des dépendances qui peuvent entrer
# en conflit (versions de pendulum, sqlalchemy, etc.). Un venv séparé pour
# dbt résout 90% des "ça marche en local mais pas en prod" headaches.
#
# Cosmos est configuré avec ExecutionMode.LOCAL + dbt_executable_path pour
# pointer vers ce venv.
#
# Doc : https://astronomer.github.io/astronomer-cosmos/getting_started/execution-modes.html
# =============================================================================

FROM quay.io/astronomer/astro-runtime:13.0.0

# -----------------------------------------------------------------------------
# Astro Runtime installe automatiquement packages.txt et requirements.txt via
# ses hooks ONBUILD. Ne pas relancer pip ici, sinon les deps sont resolues deux
# fois et le build peut rester bloque dans le resolver.
# -----------------------------------------------------------------------------

# -----------------------------------------------------------------------------
# Install dbt-snowflake dans un virtualenv séparé
# -----------------------------------------------------------------------------
# Cosmos pointera vers /usr/local/airflow/dbt_venv/bin/dbt via ExecutionConfig.
# Avantage : isolation totale des deps. dbt peut upgrader sans casser Airflow.
# -----------------------------------------------------------------------------
ENV DBT_VENV_PATH=/usr/local/airflow/dbt_venv

RUN python -m venv ${DBT_VENV_PATH} && \
    . ${DBT_VENV_PATH}/bin/activate && \
    pip install --no-cache-dir \
        dbt-core==1.11.8 \
        dbt-snowflake==1.11.4 && \
    deactivate

# -----------------------------------------------------------------------------
# Le dbt project est sync depuis ../dbt/ vers airflow/include/dbt/ par la CI
# (workflow astro_deploy_*.yml utilise rsync).
#
# Cosmos consomme include/dbt/target/manifest.json (pré-généré par la CI).
# -----------------------------------------------------------------------------
