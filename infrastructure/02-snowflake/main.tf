# =============================================================================
# Phase 1B : Provisioning Snowflake pour mcs-data-platform
# =============================================================================
# Crée :
# - 3 databases (DEV, QA, PROD) + 5 schemas chacune (LND/RAW/STG/INT/MRT)
# - 8 warehouses (par env × workload)
# - 3 resource monitors (cost guardrails par env)
# - 1 external volume Iceberg (vers le bucket S3 de 01-aws)
# - ~6 functional roles + grants
# - 2 service users (MCS_DBT_SVC, MCS_AIRFLOW_SVC)
#
# Pré-requis :
# - 00-bootstrap exécuté
# - 01-aws exécuté (premier apply, on a les ARNs S3 + IAM)
# - scripts/01-snowflake-bootstrap-user.sql exécuté manuellement
#   (crée MCS_TERRAFORM_SVC avec sa clé RSA)
# - scripts/generate-snowflake-keys.sh exécuté
#   (génère les clés pour MCS_DBT_SVC et MCS_AIRFLOW_SVC)
# =============================================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    snowflake = {
      source  = "snowflakedb/snowflake"
      version = "~> 2.0"
    }
  }

  backend "s3" {
    bucket         = "mcs-data-platform-tf-state-us-east-1"
    key            = "02-snowflake/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "mcs-data-platform-tf-lock"
    encrypt        = true
  }
}

# -----------------------------------------------------------------------------
# Provider Snowflake : auth par RSA key-pair (JWT)
# -----------------------------------------------------------------------------
# On utilise plusieurs aliases pour respecter la séparation des duties :
# - default : SYSADMIN pour databases, schemas, warehouses, external volumes
# - securityadmin : SECURITYADMIN pour roles et grants
# - useradmin : USERADMIN pour users
# -----------------------------------------------------------------------------
provider "snowflake" {
  organization_name        = var.snowflake_organization_name
  account_name             = var.snowflake_account_name
  user                     = var.snowflake_terraform_user
  authenticator            = "SNOWFLAKE_JWT"
  private_key              = file(var.snowflake_terraform_private_key_path)
  role                     = "SYSADMIN"
  preview_features_enabled = ["snowflake_external_volume_resource"]
}

provider "snowflake" {
  alias             = "securityadmin"
  organization_name = var.snowflake_organization_name
  account_name      = var.snowflake_account_name
  user              = var.snowflake_terraform_user
  authenticator     = "SNOWFLAKE_JWT"
  private_key       = file(var.snowflake_terraform_private_key_path)
  role              = "SECURITYADMIN"
}

provider "snowflake" {
  alias             = "useradmin"
  organization_name = var.snowflake_organization_name
  account_name      = var.snowflake_account_name
  user              = var.snowflake_terraform_user
  authenticator     = "SNOWFLAKE_JWT"
  private_key       = file(var.snowflake_terraform_private_key_path)
  role              = "USERADMIN"
}

# Pour créer le external volume on a besoin de ACCOUNTADMIN
provider "snowflake" {
  alias                    = "accountadmin"
  organization_name        = var.snowflake_organization_name
  account_name             = var.snowflake_account_name
  user                     = var.snowflake_terraform_user
  authenticator            = "SNOWFLAKE_JWT"
  private_key              = file(var.snowflake_terraform_private_key_path)
  role                     = "ACCOUNTADMIN"
  preview_features_enabled = ["snowflake_external_volume_resource"]
}

# -----------------------------------------------------------------------------
# Read outputs from 01-aws (cross-stack reference via remote state)
# -----------------------------------------------------------------------------
data "terraform_remote_state" "aws" {
  backend = "s3"

  config = {
    bucket = "mcs-data-platform-tf-state-us-east-1"
    key    = "01-aws/terraform.tfstate"
    region = "us-east-1"
  }
}

# -----------------------------------------------------------------------------
# Locals : configuration des envs et matrices de configuration
# -----------------------------------------------------------------------------
locals {
  environments = ["DEV", "QA", "PROD"]

  # Layers de schemas par convention (voir ADR 002)
  schema_layers = ["LND", "RAW", "STG", "INT", "MRT"]

  # Matrice des warehouses : (env, workload) → config
  warehouse_configs = {
    "DEV_DBT" = {
      env               = "DEV"
      workload          = "DBT"
      size              = "XSMALL"
      auto_suspend      = 60
      max_cluster_count = 1
    }
    "DEV_BI" = {
      env               = "DEV"
      workload          = "BI"
      size              = "XSMALL"
      auto_suspend      = 60
      max_cluster_count = 1
    }
    "QA_DBT" = {
      env               = "QA"
      workload          = "DBT"
      size              = "SMALL"
      auto_suspend      = 60
      max_cluster_count = 1
    }
    "PROD_DBT" = {
      env               = "PROD"
      workload          = "DBT"
      size              = "MEDIUM"
      auto_suspend      = 60
      max_cluster_count = 1
    }
    "PROD_BI" = {
      env               = "PROD"
      workload          = "BI"
      size              = "MEDIUM"
      auto_suspend      = 300 # 5 min pour BI multi-utilisateurs
      max_cluster_count = 3   # multi-cluster pour concurrency
    }
    "PROD_AIRFLOW" = {
      env               = "PROD"
      workload          = "AIRFLOW"
      size              = "XSMALL"
      auto_suspend      = 60
      max_cluster_count = 1
    }
    "CI_DBT" = {
      env               = "CI"
      workload          = "DBT"
      size              = "XSMALL"
      auto_suspend      = 60
      max_cluster_count = 1
    }
    "LOAD" = {
      env               = "SHARED"
      workload          = "LOAD"
      size              = "XSMALL"
      auto_suspend      = 60
      max_cluster_count = 1
    }
  }

  # Time travel par env
  data_retention_days = {
    DEV  = 1
    QA   = 7
    PROD = 30
  }
}
