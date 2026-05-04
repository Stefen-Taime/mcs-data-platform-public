#!/usr/bin/env bash
set -euo pipefail

: "${DBT_ARTIFACTS_BUCKET:?DBT_ARTIFACTS_BUCKET is required}"

destination="${1:-dbt/target/manifest.json}"
mkdir -p "$(dirname "${destination}")"

for manifest_key in prod/manifest.json docs/manifest.json; do
  if aws s3 cp "s3://${DBT_ARTIFACTS_BUCKET}/${manifest_key}" "${destination}" 2>/dev/null; then
    echo "Manifest downloaded from s3://${DBT_ARTIFACTS_BUCKET}/${manifest_key}"
    exit 0
  fi
done

echo "No prod/docs manifest found in S3; Cosmos will fallback to dbt ls."
