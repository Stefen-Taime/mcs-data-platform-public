#!/bin/bash
# =============================================================================
# Génère les paires de clés RSA pour les service users Snowflake
# =============================================================================
# Source officielle :
# https://docs.snowflake.com/en/user-guide/key-pair-auth
#
# Usage :
#   ./scripts/generate-snowflake-keys.sh
#
# Génère :
#   scripts/keys/<user>_key.p8       (clé privée, JAMAIS commit)
#   scripts/keys/<user>_key.pub      (clé publique, à coller dans Snowflake)
# =============================================================================

set -euo pipefail

KEYS_DIR="$(dirname "$0")/keys"
USERS=("terraform_svc" "dbt_svc" "airflow_svc")

# Création du dossier si absent
mkdir -p "$KEYS_DIR"
chmod 700 "$KEYS_DIR"

echo "🔑 Génération des clés RSA dans $KEYS_DIR"
echo

for USER in "${USERS[@]}"; do
    PRIVATE_KEY="$KEYS_DIR/${USER}_key.p8"
    PUBLIC_KEY="$KEYS_DIR/${USER}_key.pub"

    if [[ -f "$PRIVATE_KEY" ]]; then
        echo "⚠️  $PRIVATE_KEY existe déjà, skip."
        continue
    fi

    echo "→ Génération pour $USER..."

    # Génère la clé privée non-encryptée au format PKCS#8 (requis par Snowflake)
    # Note : on utilise pas de passphrase pour simplifier le POC.
    # En PROD, ajoute -v2 aes-256-cbc et stocke la passphrase dans Secrets Manager.
    openssl genrsa 2048 2>/dev/null \
        | openssl pkcs8 -topk8 -inform PEM -out "$PRIVATE_KEY" -nocrypt

    # Extrait la clé publique
    openssl rsa -in "$PRIVATE_KEY" -pubout -out "$PUBLIC_KEY" 2>/dev/null

    chmod 600 "$PRIVATE_KEY"
    chmod 644 "$PUBLIC_KEY"

    echo "  ✓ Privée : $PRIVATE_KEY (chmod 600)"
    echo "  ✓ Publique : $PUBLIC_KEY"
    echo
done

echo "✅ Génération terminée."
echo
echo "Prochaine étape : connecte-toi à Snowflake comme ACCOUNTADMIN et exécute :"
echo
for USER in "${USERS[@]}"; do
    PUBLIC_KEY="$KEYS_DIR/${USER}_key.pub"
    USER_UPPER=$(echo "$USER" | tr '[:lower:]' '[:upper:]')
    PUBLIC_KEY_CONTENT=$(grep -v "^-----" "$PUBLIC_KEY" | tr -d '\n')

    echo "-- $USER"
    echo "ALTER USER MCS_${USER_UPPER} SET RSA_PUBLIC_KEY = '$PUBLIC_KEY_CONTENT';"
    echo
done
