"""
Centralised configuration des sources de données.

Source : repo GitHub Stefen-Taime/open-source-data
4 domaines : user (JSON), company (JSON), commerce (CSV), stripe (CSV)
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Literal


@dataclass(frozen=True)
class SourceConfig:
    """Configuration d'un domaine source."""

    name: str
    """Nom du domaine (user, company, commerce, stripe)"""

    file_format: Literal["json", "csv"]
    """Format du fichier source"""

    github_path: str
    """Path relatif depuis la base URL du repo"""

    snowflake_table: str
    """Table Iceberg de destination dans RAW schema"""

    s3_landing_prefix: str
    """Prefix S3 où le fichier est déposé en landing"""

    description: str
    """Documentation business"""


SOURCES: list[SourceConfig] = [
    SourceConfig(
        name="user",
        file_format="json",
        github_path="data/user/json/users.json",
        snowflake_table="USER",
        s3_landing_prefix="user/",
        description="Données utilisateurs (master data B2C)",
    ),
    SourceConfig(
        name="company",
        file_format="json",
        github_path="data/company/json/json_company_20260305_1.json",
        snowflake_table="COMPANY",
        s3_landing_prefix="company/",
        description="Données entreprises B2B",
    ),
    SourceConfig(
        name="commerce",
        file_format="csv",
        github_path="data/commerce/csv/csv_commerce_20260305_1.csv",
        snowflake_table="COMMERCE",
        s3_landing_prefix="commerce/",
        description="Transactions e-commerce / orders",
    ),
    SourceConfig(
        name="stripe",
        file_format="csv",
        github_path="data/stripe/csv/csv_stripe_20260305_1.csv",
        snowflake_table="STRIPE",
        s3_landing_prefix="stripe/",
        description="Paiements Stripe (PII : amounts en cents)",
    ),
]


# Lookup utility
def get_source(name: str) -> SourceConfig:
    """Retourne la config pour un domaine donné."""
    for source in SOURCES:
        if source.name == name:
            return source
    raise ValueError(f"Source inconnue : {name}. Options : {[s.name for s in SOURCES]}")
