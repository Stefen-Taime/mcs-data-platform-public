# =============================================================================
# Outputs Phase 1B — Snowflake
# =============================================================================

# -----------------------------------------------------------------------------
# CRITIQUE : ARN de l'IAM user créé par Snowflake
# -----------------------------------------------------------------------------
# Cette valeur doit être copiée dans 01-aws/terraform.tfvars pour le 2e apply.
# -----------------------------------------------------------------------------
output "snowflake_iam_user_arn" {
  description = "ARN de l'IAM user créé par Snowflake. À mettre dans 01-aws/terraform.tfvars (variable snowflake_iam_user_arn) puis relancer terraform apply là-bas."
  value       = module.external_volume.snowflake_iam_user_arn
}

output "verify_external_volume_command" {
  description = "Commande SQL à exécuter après le 2e apply de 01-aws pour valider le external volume"
  value       = module.external_volume.verify_command
}

# -----------------------------------------------------------------------------
# Databases
# -----------------------------------------------------------------------------
output "databases" {
  description = "Map des databases créées"
  value = {
    for env in local.environments : env => module.database[env].name
  }
}

# -----------------------------------------------------------------------------
# Warehouses
# -----------------------------------------------------------------------------
output "warehouses" {
  description = "Map des warehouses créés"
  value = {
    for k, v in module.warehouse : k => v.name
  }
}

# -----------------------------------------------------------------------------
# Service users
# -----------------------------------------------------------------------------
output "dbt_service_user" {
  description = "Service user pour dbt"
  value       = module.user_dbt_svc.name
}

output "airflow_service_user" {
  description = "Service user pour Airflow"
  value       = module.user_airflow_svc.name
}

# -----------------------------------------------------------------------------
# Roles
# -----------------------------------------------------------------------------
output "roles" {
  description = "Liste des rôles créés"
  value = [
    module.role_dbt_transformer.name,
    module.role_airflow_operator.name,
    module.role_dev_engineer.name,
    module.role_bi_reader.name,
  ]
}

# -----------------------------------------------------------------------------
# Connection info pour configurer dbt et Airflow
# -----------------------------------------------------------------------------
output "dbt_connection_config" {
  description = "Snippet à mettre dans dbt profiles.yml"
  value       = <<-EOT
    mcs_data_platform:
      target: dev
      outputs:
        dev:
          type: snowflake
          account: ${var.snowflake_organization_name}-${var.snowflake_account_name}
          user: ${module.user_dbt_svc.name}
          private_key_path: <path/to/dbt_svc_key.p8>
          authenticator: jwt
          role: ${module.role_dbt_transformer.name}
          database: ${module.database["DEV"].name}
          warehouse: MCS_DEV_DBT_WH
          schema: DBT_DEV
          threads: 4
        ci:
          type: snowflake
          account: ${var.snowflake_organization_name}-${var.snowflake_account_name}
          user: ${module.user_dbt_svc.name}
          private_key_path: <path/to/dbt_svc_key.p8>
          authenticator: jwt
          role: ${module.role_dbt_transformer.name}
          database: ${module.database["QA"].name}
          warehouse: MCS_CI_DBT_WH
          schema: "DBT_PR_{{ env_var('PR_NUMBER', 'LOCAL') }}"
          threads: 4
        prod:
          type: snowflake
          account: ${var.snowflake_organization_name}-${var.snowflake_account_name}
          user: ${module.user_dbt_svc.name}
          private_key_path: <path/to/dbt_svc_key.p8>
          authenticator: jwt
          role: ${module.role_dbt_transformer.name}
          database: ${module.database["PROD"].name}
          warehouse: MCS_PROD_DBT_WH
          schema: ANALYTICS
          threads: 8
  EOT
}
