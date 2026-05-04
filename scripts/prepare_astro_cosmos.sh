#!/usr/bin/env bash
set -euo pipefail

# Prepare the Astro project layout expected by Cosmos:
# - copy the dbt project under airflow/include/dbt
# - copy a pre-generated manifest when available

mkdir -p airflow/include/dbt

rsync -a --delete \
  --exclude='target/' \
  --exclude='dbt_packages/' \
  --exclude='logs/' \
  --exclude='.venv/' \
  dbt/ airflow/include/dbt/

if [ -f "dbt/target/manifest.json" ]; then
  mkdir -p airflow/include/dbt/target
  cp dbt/target/manifest.json airflow/include/dbt/target/manifest.json
  echo "Manifest copied to airflow/include/dbt/target/manifest.json"
else
  echo "No dbt/target/manifest.json found; Cosmos will fallback to dbt ls."
fi
