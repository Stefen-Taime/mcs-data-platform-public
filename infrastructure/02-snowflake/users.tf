# =============================================================================
# Service users : MCS_DBT_SVC, MCS_AIRFLOW_SVC
# =============================================================================
# Auth par RSA key-pair seulement (best practice 2026, mandatory pour services).
# Les clés doivent être générées AVANT cet apply via :
#   ./scripts/generate-snowflake-keys.sh
#
# Le contenu des fichiers .pub est fourni via terraform.tfvars (sans header/footer).
# =============================================================================

# -----------------------------------------------------------------------------
# Service user pour dbt
# -----------------------------------------------------------------------------
module "user_dbt_svc" {
  source = "../../modules/snowflake/service-user"

  providers = {
    snowflake = snowflake.useradmin
  }

  name    = "MCS_DBT_SVC"
  comment = "Service user pour dbt (run via Airflow + dbt Cloud + GitHub Actions CI)"

  rsa_public_key = var.dbt_svc_rsa_public_key

  default_warehouse = "MCS_DEV_DBT_WH" # Sera override par target dbt
  default_role      = module.role_dbt_transformer.name
}

resource "snowflake_grant_account_role" "dbt_svc_role" {
  provider = snowflake.securityadmin

  role_name = module.role_dbt_transformer.name
  user_name = module.user_dbt_svc.name
}

# -----------------------------------------------------------------------------
# Service user pour Airflow
# -----------------------------------------------------------------------------
module "user_airflow_svc" {
  source = "../../modules/snowflake/service-user"

  providers = {
    snowflake = snowflake.useradmin
  }

  name    = "MCS_AIRFLOW_SVC"
  comment = "Service user pour Airflow (orchestration + ingestion COPY INTO)"

  rsa_public_key = var.airflow_svc_rsa_public_key

  default_warehouse = "MCS_LOAD_WH"
  default_role      = module.role_airflow_operator.name
}

resource "snowflake_grant_account_role" "airflow_svc_role" {
  provider = snowflake.securityadmin

  role_name = module.role_airflow_operator.name
  user_name = module.user_airflow_svc.name
}

# -----------------------------------------------------------------------------
# Human user (toi)
# -----------------------------------------------------------------------------
# Note : pour un human user en 2026, MFA est mandatory. On utilise la
# resource snowflake_user (pas snowflake_service_user).
# La création initiale se fait avec un mot de passe temporaire qui doit
# être changé à la première connexion.
# -----------------------------------------------------------------------------
resource "snowflake_user" "human_user" {
  provider = snowflake.useradmin

  name         = var.human_user_name
  login_name   = var.human_user_login
  email        = var.human_user_email
  display_name = var.human_user_display_name

  must_change_password = true
  password             = var.human_user_initial_password # Changera à la 1ère connexion

  default_warehouse = "MCS_DEV_DBT_WH"
  default_role      = module.role_dev_engineer.name
  default_namespace = "MCS_DEV_DWH.MRT"

  comment = "Lead architect / data engineer"
}

resource "snowflake_grant_account_role" "human_user_dev_role" {
  provider = snowflake.securityadmin

  role_name = module.role_dev_engineer.name
  user_name = snowflake_user.human_user.name
}
