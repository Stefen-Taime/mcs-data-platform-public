"""
Helpers pour Snowflake : auth RSA key-pair, COPY INTO Iceberg, etc.
"""

from __future__ import annotations

import base64
import os
from functools import lru_cache

from cryptography.hazmat.backends import default_backend
from cryptography.hazmat.primitives import serialization


@lru_cache(maxsize=1)
def get_snowflake_private_key_bytes() -> bytes:
    """
    Charge la clé privée RSA Snowflake depuis l'env var SNOWFLAKE_PRIVATE_KEY_B64.

    Cette env var est injectée par Terraform 03-astro/main.tf en tant que
    secret Astro (encryptée at-rest, decryptée au runtime).

    Returns:
        Bytes de la clé privée au format DER (consommable par snowflake-connector).
    """
    private_key_b64 = os.environ.get("SNOWFLAKE_PRIVATE_KEY_B64")
    if not private_key_b64:
        raise ValueError(
            "SNOWFLAKE_PRIVATE_KEY_B64 env var is required but not set. "
            "Vérifier la config Astro deployment ou airflow_settings.yaml en local."
        )

    # Décode du base64 vers le PEM bytes
    pem_bytes = base64.b64decode(private_key_b64)

    # Parse le PEM et re-serialize en DER (format attendu par snowflake-connector)
    private_key = serialization.load_pem_private_key(
        pem_bytes,
        password=None,  # Notre POC utilise des clés sans passphrase
        backend=default_backend(),
    )

    return private_key.private_bytes(
        encoding=serialization.Encoding.DER,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )


def get_snowflake_connection_kwargs(
    role: str = "MCS_AIRFLOW_OPERATOR",
    warehouse: str | None = None,
    database: str | None = None,
    schema: str | None = None,
) -> dict:
    """
    Construit les kwargs pour SnowflakeHook ou snowflake-connector-python.

    Utilise l'auth RSA key-pair JWT (pas de password).

    Args:
        role: Rôle Snowflake à utiliser
        warehouse: Warehouse (None = default du user)
        database: Database (None = default du user)
        schema: Schema (None = default du user)

    Returns:
        Dict de kwargs prêts à passer à SnowflakeHook ou snowflake.connector.connect()
    """
    kwargs = {
        "account": os.environ["SNOWFLAKE_ACCOUNT"],
        "user": os.environ.get("SNOWFLAKE_USER", "MCS_AIRFLOW_SVC"),
        "private_key": get_snowflake_private_key_bytes(),
        "role": role,
        "authenticator": "snowflake_jwt",
    }

    if warehouse:
        kwargs["warehouse"] = warehouse
    if database:
        kwargs["database"] = database
    if schema:
        kwargs["schema"] = schema

    return kwargs


def get_database_for_target() -> str:
    """
    Retourne la database Snowflake correspondant au DBT_TARGET courant.

    DEV  → MCS_DEV_DWH
    QA   → MCS_QA_DWH
    PROD → MCS_PROD_DWH
    """
    target = os.environ.get("DBT_TARGET", "dev").lower()
    mapping = {
        "dev": "MCS_DEV_DWH",
        "qa": "MCS_QA_DWH",
        "prod": "MCS_PROD_DWH",
    }
    if target not in mapping:
        raise ValueError(f"DBT_TARGET inconnu : {target}. Options : {list(mapping)}")
    return mapping[target]


def get_warehouse_for_workload(workload: str = "ingest") -> str:
    """
    Retourne le warehouse Snowflake adapté au workload.

    workload = 'ingest' | 'dbt' | 'load'
    """
    target = os.environ.get("DBT_TARGET", "dev").upper()
    workload_upper = workload.upper()
    return f"MCS_{target}_{workload_upper}_WH"
