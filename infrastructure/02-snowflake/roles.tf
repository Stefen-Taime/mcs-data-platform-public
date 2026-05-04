# =============================================================================
# Roles : functional roles + access roles (pattern hybride)
# =============================================================================
# Voir docs/architecture-decision-records/003-rbac-strategy.md pour la justif.
#
# Hiérarchie créée ici :
#
#   SYSADMIN (built-in)
#     ├── MCS_DEV_ENGINEER       (toi en local + dev preview)
#     ├── MCS_QA_DEPLOY          (CI/CD vers QA)
#     ├── MCS_PROD_DEPLOY        (CI/CD vers PROD)
#     ├── MCS_BI_READER          (BI tools, lecture prod seulement)
#     ├── MCS_DBT_TRANSFORMER    (service user dbt)
#     └── MCS_AIRFLOW_OPERATOR   (service user Airflow)
# =============================================================================

# -----------------------------------------------------------------------------
# Helper : générer la liste de schema_grants pour un env donné
# -----------------------------------------------------------------------------
locals {
  # Pour chaque env, génère la liste des grants USAGE sur tous les schemas
  schemas_per_env = {
    for env in local.environments : env => [
      for layer in local.schema_layers : {
        database_name = "MCS_${env}_DWH"
        schema_name   = layer
        privileges    = ["USAGE"]
      }
    ]
  }

  # Pour les access roles RW : USAGE + CREATE sur les schemas
  schemas_rw_per_env = {
    for env in local.environments : env => [
      for layer in local.schema_layers : {
        database_name = "MCS_${env}_DWH"
        schema_name   = layer
        privileges = [
          "USAGE",
          "CREATE TABLE",
          "CREATE VIEW",
          "CREATE MATERIALIZED VIEW",
          "CREATE SEQUENCE",
          "CREATE STAGE",
          "CREATE FILE FORMAT",
          "CREATE FUNCTION",
          "CREATE PROCEDURE",
          "CREATE STREAM",
          "CREATE TASK",
        ]
      }
    ]
  }

  # Privileges par type d'objet (Snowflake ne supporte pas les memes partout)
  # Note: MATERIALIZED VIEWS et VIEWS future grants require schema ownership.
  # For POC, we only do future grants on TABLES (most critical for dbt).
  # VIEWS/MATVIEWS get "all" grants on existing objects only.
  object_type_privileges_rw = {
    "TABLES" = ["SELECT", "INSERT", "UPDATE", "DELETE", "TRUNCATE", "REFERENCES"]
    "VIEWS"  = ["SELECT", "REFERENCES"]
  }

  # Types for future grants only (subset that works with SECURITYADMIN)
  object_type_privileges_rw_future = {
    "TABLES" = ["SELECT", "INSERT", "UPDATE", "DELETE", "TRUNCATE", "REFERENCES"]
  }

  # Pour les access roles, grants on ALL existing + future (TABLES only for future)
  future_schema_objects_grants_rw = {
    for env in local.environments : env => flatten([
      for layer in local.schema_layers : [
        for object_type, privileges in local.object_type_privileges_rw : {
          database_name = "MCS_${env}_DWH"
          schema_name   = layer
          object_type   = object_type
          privileges    = privileges
          on_future     = contains(keys(local.object_type_privileges_rw_future), object_type)
          on_all        = true
        }
      ]
    ])
  }

  # Pour les access roles RO : SELECT seulement
  future_schema_objects_grants_ro = {
    for env in local.environments : env => flatten([
      for layer in local.schema_layers : [
        for object_type in ["TABLES", "VIEWS"] : {
          database_name = "MCS_${env}_DWH"
          schema_name   = layer
          object_type   = object_type
          privileges    = ["SELECT"]
          on_future     = object_type == "TABLES"
          on_all        = true
        }
      ]
    ])
  }
}

# -----------------------------------------------------------------------------
# MCS_DBT_TRANSFORMER : le rôle utilisé par dbt pour transformer
# -----------------------------------------------------------------------------
# A besoin de R/W sur tous les schemas dans tous les envs (le dbt service user
# pourrait être restreint par env, mais pour POC on simplifie).
# -----------------------------------------------------------------------------
module "role_dbt_transformer" {
  source = "../../modules/snowflake/role"

  providers = {
    snowflake = snowflake.securityadmin
  }

  name    = "MCS_DBT_TRANSFORMER"
  comment = "Rôle utilisé par le service user dbt pour transformer la donnée"

  granted_to_roles = ["SYSADMIN"]

  # USAGE + CREATE SCHEMA sur les 3 databases.
  # CREATE SCHEMA permet a dbt de creer les schemas dynamiques de dev/CI
  # et evite les echecs au premier run si un schema applicatif manque.
  database_privileges = {
    "MCS_DEV_DWH"  = ["USAGE", "CREATE SCHEMA"]
    "MCS_QA_DWH"   = ["USAGE", "CREATE SCHEMA"]
    "MCS_PROD_DWH" = ["USAGE", "CREATE SCHEMA"]
  }

  # USAGE sur tous les warehouses dbt
  warehouse_privileges = {
    "MCS_DEV_DBT_WH"  = ["USAGE", "OPERATE"]
    "MCS_QA_DBT_WH"   = ["USAGE", "OPERATE"]
    "MCS_PROD_DBT_WH" = ["USAGE", "OPERATE"]
    "MCS_CI_DBT_WH"   = ["USAGE", "OPERATE"]
  }

  # USAGE + CREATE sur tous les schemas dans tous les envs
  schema_grants = flatten([
    local.schemas_rw_per_env["DEV"],
    local.schemas_rw_per_env["QA"],
    local.schemas_rw_per_env["PROD"],
  ])

  # Future grants : full access sur les futurs objets dans STG/INT/MRT
  schema_objects_grants = flatten([
    local.future_schema_objects_grants_rw["DEV"],
    local.future_schema_objects_grants_rw["QA"],
    local.future_schema_objects_grants_rw["PROD"],
  ])
}

# -----------------------------------------------------------------------------
# MCS_AIRFLOW_OPERATOR : le rôle utilisé par Airflow pour orchestrer
# -----------------------------------------------------------------------------
# Surtout besoin de pouvoir charger les fichiers (RAW) et trigger dbt runs.
# -----------------------------------------------------------------------------
module "role_airflow_operator" {
  source = "../../modules/snowflake/role"

  providers = {
    snowflake = snowflake.securityadmin
  }

  name    = "MCS_AIRFLOW_OPERATOR"
  comment = "Rôle utilisé par Airflow pour l'orchestration et l'ingestion"

  granted_to_roles = ["SYSADMIN"]

  database_privileges = {
    "MCS_DEV_DWH"  = ["USAGE"]
    "MCS_QA_DWH"   = ["USAGE"]
    "MCS_PROD_DWH" = ["USAGE"]
  }

  warehouse_privileges = {
    "MCS_LOAD_WH"         = ["USAGE", "OPERATE"]
    "MCS_PROD_AIRFLOW_WH" = ["USAGE", "OPERATE"]
  }

  # USAGE + CREATE sur LND et RAW (Airflow ingère ici)
  schema_grants = concat(
    [
      for env in local.environments : {
        database_name = "MCS_${env}_DWH"
        schema_name   = "LND"
        privileges    = ["USAGE", "CREATE TABLE", "CREATE STAGE", "CREATE FILE FORMAT"]
      }
    ],
    [
      for env in local.environments : {
        database_name = "MCS_${env}_DWH"
        schema_name   = "RAW"
        privileges    = ["USAGE", "CREATE TABLE", "CREATE STAGE", "CREATE FILE FORMAT"]
      }
    ]
  )

  schema_objects_grants = [
    for env in local.environments : {
      database_name = "MCS_${env}_DWH"
      schema_name   = "RAW"
      object_type   = "TABLES"
      privileges    = ["SELECT", "INSERT", "UPDATE", "DELETE", "TRUNCATE", "REFERENCES"]
      on_future     = true
      on_all        = true
    }
  ]
}

# -----------------------------------------------------------------------------
# MCS_DEV_ENGINEER : tes droits perso quand tu travailles en local
# -----------------------------------------------------------------------------
# R/W sur DEV, R only sur PROD (pour debug sans risque)
# -----------------------------------------------------------------------------
module "role_dev_engineer" {
  source = "../../modules/snowflake/role"

  providers = {
    snowflake = snowflake.securityadmin
  }

  name    = "MCS_DEV_ENGINEER"
  comment = "Rôle pour les data engineers en local (DEV R/W, PROD R/O)"

  granted_to_roles = ["SYSADMIN"]

  database_privileges = {
    "MCS_DEV_DWH"  = ["USAGE", "MONITOR"]
    "MCS_QA_DWH"   = ["USAGE", "MONITOR"]
    "MCS_PROD_DWH" = ["USAGE", "MONITOR"]
  }

  warehouse_privileges = {
    "MCS_DEV_DBT_WH" = ["USAGE", "OPERATE"]
    "MCS_DEV_BI_WH"  = ["USAGE", "OPERATE"]
  }

  # R/W sur DEV
  schema_grants = local.schemas_rw_per_env["DEV"]
  schema_objects_grants = concat(
    local.future_schema_objects_grants_rw["DEV"],
    # R/O sur PROD pour debug
    local.future_schema_objects_grants_ro["PROD"],
  )
}

# -----------------------------------------------------------------------------
# MCS_BI_READER : pour les outils BI, lecture prod seulement
# -----------------------------------------------------------------------------
module "role_bi_reader" {
  source = "../../modules/snowflake/role"

  providers = {
    snowflake = snowflake.securityadmin
  }

  name    = "MCS_BI_READER"
  comment = "Rôle read-only sur PROD pour les outils BI (Tableau, Sigma, Looker)"

  granted_to_roles = ["SYSADMIN"]

  database_privileges = {
    "MCS_PROD_DWH" = ["USAGE", "MONITOR"]
  }

  warehouse_privileges = {
    "MCS_PROD_BI_WH" = ["USAGE", "OPERATE"]
  }

  # USAGE sur tous les schemas mais SELECT seulement sur les objets
  schema_grants         = local.schemas_per_env["PROD"]
  schema_objects_grants = local.future_schema_objects_grants_ro["PROD"]
}
