# =============================================================================
# Phase 5 — Astro Workspaces + Deployments
# =============================================================================
# Crée :
# - 1 Workspace (container logique pour les deployments)
# - 3 Deployments (dev/qa/prod) en STANDARD type (multi-tenant, simple)
# - 3 API tokens (1 par deployment) pour les CI deploys via GitHub Actions
#
# Pourquoi STANDARD plutôt que DEDICATED :
# - Pas besoin de provisionner un cluster K8s dédié (économie ~$1k+/mois)
# - Multi-tenant managé par Astronomer mais isolé par K8s namespace
# - Match parfait pour un POC où on prouve la valeur, pas la scale
#
# Si Belron veut plus tard un cluster dédié (compliance, networking privé) :
# changer type = "DEDICATED" et ajouter un astro_cluster resource.
# =============================================================================

locals {
  workspace_name = "${var.project_name}-data-platform"

  common_env_vars = [
    {
      key       = "DBT_TARGET"
      value     = "" # Override par environment dans chaque deployment
      is_secret = false
    },
    {
      key       = "SNOWFLAKE_ACCOUNT"
      value     = var.snowflake_account
      is_secret = true
    },
    {
      key       = "SNOWFLAKE_USER"
      value     = var.snowflake_user
      is_secret = true
    },
    {
      key       = "SNOWFLAKE_PRIVATE_KEY_B64"
      value     = var.snowflake_private_key_b64
      is_secret = true
    },
  ]
}

# -----------------------------------------------------------------------------
# Workspace : container logique pour tous les deployments
# -----------------------------------------------------------------------------
resource "astro_workspace" "main" {
  name        = local.workspace_name
  description = "Data platform workspace : ingestion, transformation et orchestration."

  # cicd_enforced_default : désactivé sur trial (feature payante).
  # En prod payant, mettre à true pour forcer les changements via CI/CD uniquement.
  cicd_enforced_default = false
}

# =============================================================================
# DEV deployment : low-cost, scheduled hibernation
# =============================================================================
resource "astro_deployment" "dev" {
  name                           = "${var.project_name}-airflow-dev"
  description                    = "DEV : sandbox pour tester les DAGs avant promotion vers QA"
  type                           = "STANDARD"
  workspace_id                   = astro_workspace.main.id
  cloud_provider                 = var.cloud_provider
  region                         = var.region
  original_astro_runtime_version = var.astro_runtime_version

  # Configuration low-cost pour DEV
  executor              = "CELERY"
  is_dag_deploy_enabled = true
  is_cicd_enforced      = false # trial ne supporte pas CI/CD enforcement
  is_development_mode   = true  # ← active l'hibernation programmable
  is_high_availability  = false

  scheduler_size = "SMALL"

  worker_queues = [
    {
      name               = "default"
      is_default         = true
      astro_machine      = "A5"
      min_worker_count   = 0
      max_worker_count   = 2
      worker_concurrency = 15
    }
  ]

  # Quotas : suffisant pour le développement, prévient les coûts runaway
  resource_quota_cpu    = "10"
  resource_quota_memory = "20Gi"

  default_task_pod_cpu    = "0.25"
  default_task_pod_memory = "0.5Gi"

  contact_emails = var.contact_emails

  environment_variables = concat(
    [
      {
        key       = "DBT_TARGET"
        value     = "dev"
        is_secret = false
      },
      {
        key       = "AIRFLOW__CORE__DEFAULT_TIMEZONE"
        value     = "America/Montreal"
        is_secret = false
      },
      {
        key       = "AIRFLOW_CONN_SNOWFLAKE_DEFAULT"
        value     = "snowflake://${var.snowflake_user}:@${var.snowflake_account}.snowflakecomputing.com/MCS_DEV_DWH/RAW?account=${var.snowflake_account}&warehouse=MCS_DEV_DBT_WH&role=MCS_AIRFLOW_OPERATOR&authenticator=snowflake_jwt&private_key_content_base64=${var.snowflake_private_key_b64}"
        is_secret = true
      },
    ],
    [for env in local.common_env_vars : env if env.key != "DBT_TARGET"]
  )

  # Note: scheduled_hibernation non supporté dans astro provider v1.2.4
  # L'hibernation DEV peut être configurée manuellement via l'UI Astro
  # ou via l'API REST après le déploiement initial.
}

# =============================================================================
# QA deployment : médium, simulation pré-prod
# =============================================================================
resource "astro_deployment" "qa" {
  name                           = "${var.project_name}-airflow-qa"
  description                    = "QA : validation pré-production des DAGs et de la donnée"
  type                           = "STANDARD"
  workspace_id                   = astro_workspace.main.id
  cloud_provider                 = var.cloud_provider
  region                         = var.region
  original_astro_runtime_version = var.astro_runtime_version

  executor              = "CELERY"
  is_dag_deploy_enabled = true
  is_cicd_enforced      = false # trial ne supporte pas CI/CD enforcement
  is_development_mode   = false # QA tourne 24/7 pour les tests intégrés
  is_high_availability  = false # Pas de HA en QA, on économise

  scheduler_size = "SMALL"

  worker_queues = [
    {
      name               = "default"
      is_default         = true
      astro_machine      = "A5"
      min_worker_count   = 0
      max_worker_count   = 3
      worker_concurrency = 15
    }
  ]

  resource_quota_cpu    = "10"
  resource_quota_memory = "20Gi"

  default_task_pod_cpu    = "0.5"
  default_task_pod_memory = "1Gi"

  contact_emails = var.contact_emails

  environment_variables = concat(
    [
      {
        key       = "DBT_TARGET"
        value     = "qa"
        is_secret = false
      },
      {
        key       = "AIRFLOW__CORE__DEFAULT_TIMEZONE"
        value     = "America/Montreal"
        is_secret = false
      },
      {
        key       = "AIRFLOW_CONN_SNOWFLAKE_DEFAULT"
        value     = "snowflake://${var.snowflake_user}:@${var.snowflake_account}.snowflakecomputing.com/MCS_QA_DWH/RAW?account=${var.snowflake_account}&warehouse=MCS_QA_DBT_WH&role=MCS_AIRFLOW_OPERATOR&authenticator=snowflake_jwt&private_key_content_base64=${var.snowflake_private_key_b64}"
        is_secret = true
      },
    ],
    [for env in local.common_env_vars : env if env.key != "DBT_TARGET"]
  )
}

# =============================================================================
# PROD deployment : haute dispo, scheduler MEDIUM
# =============================================================================
resource "astro_deployment" "prod" {
  name                           = "${var.project_name}-airflow-prod"
  description                    = "PROD : pipelines de production avec haute disponibilité"
  type                           = "STANDARD"
  workspace_id                   = astro_workspace.main.id
  cloud_provider                 = var.cloud_provider
  region                         = var.region
  original_astro_runtime_version = var.astro_runtime_version

  executor              = "CELERY"
  is_dag_deploy_enabled = true
  is_cicd_enforced      = false # trial ne supporte pas CI/CD enforcement
  is_development_mode   = false
  is_high_availability  = false # trial ne supporte pas HA

  scheduler_size = "SMALL" # trial limite à SMALL uniquement

  worker_queues = [
    {
      name               = "default"
      is_default         = true
      astro_machine      = "A5"
      min_worker_count   = 0
      max_worker_count   = 5
      worker_concurrency = 15
    }
  ]

  resource_quota_cpu    = "10"
  resource_quota_memory = "20Gi"

  default_task_pod_cpu    = "0.5"
  default_task_pod_memory = "1Gi"

  contact_emails = var.contact_emails

  environment_variables = concat(
    [
      {
        key       = "DBT_TARGET"
        value     = "prod"
        is_secret = false
      },
      {
        key       = "AIRFLOW__CORE__DEFAULT_TIMEZONE"
        value     = "America/Montreal"
        is_secret = false
      },
      {
        key       = "AIRFLOW_CONN_SNOWFLAKE_DEFAULT"
        value     = "snowflake://${var.snowflake_user}:@${var.snowflake_account}.snowflakecomputing.com/MCS_PROD_DWH/RAW?account=${var.snowflake_account}&warehouse=MCS_PROD_DBT_WH&role=MCS_AIRFLOW_OPERATOR&authenticator=snowflake_jwt&private_key_content_base64=${var.snowflake_private_key_b64}"
        is_secret = true
      },
    ],
    [for env in local.common_env_vars : env if env.key != "DBT_TARGET"]
  )
}

# =============================================================================
# Deployment API Tokens — pour les CI deploys via GitHub Actions
# =============================================================================
# 1 token par deployment, avec rôle DEPLOYMENT_ADMIN (peut deploy mais pas modifier infra).
# Les tokens sont sensibles : output marqué sensitive.
# Expirent après 1 an, à rotater manuellement (notifications par email à 30j de l'expiration).
# =============================================================================

resource "astro_api_token" "dev_deployer" {
  name        = "github-actions-deployer-dev"
  description = "Token pour deploy depuis GitHub Actions vers DEV"
  type        = "DEPLOYMENT"

  roles = [
    {
      role        = "DEPLOYMENT_ADMIN"
      entity_id   = astro_deployment.dev.id
      entity_type = "DEPLOYMENT"
    }
  ]

  expiry_period_in_days = 365
}

resource "astro_api_token" "qa_deployer" {
  name        = "github-actions-deployer-qa"
  description = "Token pour deploy depuis GitHub Actions vers QA"
  type        = "DEPLOYMENT"

  roles = [
    {
      role        = "DEPLOYMENT_ADMIN"
      entity_id   = astro_deployment.qa.id
      entity_type = "DEPLOYMENT"
    }
  ]

  expiry_period_in_days = 365
}

resource "astro_api_token" "prod_deployer" {
  name        = "github-actions-deployer-prod"
  description = "Token pour deploy depuis GitHub Actions vers PROD"
  type        = "DEPLOYMENT"

  roles = [
    {
      role        = "DEPLOYMENT_ADMIN"
      entity_id   = astro_deployment.prod.id
      entity_type = "DEPLOYMENT"
    }
  ]

  expiry_period_in_days = 365
}
