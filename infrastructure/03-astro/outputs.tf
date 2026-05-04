# =============================================================================
# Outputs Phase 5
# =============================================================================
# IDs et tokens à fournir aux GitHub Secrets pour les CI deploys.
# =============================================================================

output "workspace_id" {
  description = "ID du workspace Astro principal"
  value       = astro_workspace.main.id
}

output "workspace_name" {
  description = "Nom du workspace"
  value       = astro_workspace.main.name
}

# -----------------------------------------------------------------------------
# Deployment IDs (à fournir aux workflows GitHub Actions)
# -----------------------------------------------------------------------------

output "dev_deployment_id" {
  description = "ID du deployment DEV (à fournir au workflow astro_deploy_dev.yml)"
  value       = astro_deployment.dev.id
}

output "qa_deployment_id" {
  description = "ID du deployment QA"
  value       = astro_deployment.qa.id
}

output "prod_deployment_id" {
  description = "ID du deployment PROD"
  value       = astro_deployment.prod.id
}

# -----------------------------------------------------------------------------
# API Tokens (sensibles : à mettre dans GitHub Secrets)
# -----------------------------------------------------------------------------
# Récupération sans display :
#   terraform output -raw dev_deployer_token | gh secret set ASTRO_API_TOKEN_DEV
# -----------------------------------------------------------------------------

output "dev_deployer_token" {
  description = "API token pour le CI/CD DEV. À mettre dans GitHub Secrets : ASTRO_API_TOKEN_DEV"
  value       = astro_api_token.dev_deployer.token
  sensitive   = true
}

output "qa_deployer_token" {
  description = "API token pour le CI/CD QA. À mettre dans GitHub Secrets : ASTRO_API_TOKEN_QA"
  value       = astro_api_token.qa_deployer.token
  sensitive   = true
}

output "prod_deployer_token" {
  description = "API token pour le CI/CD PROD. À mettre dans GitHub Secrets : ASTRO_API_TOKEN_PROD"
  value       = astro_api_token.prod_deployer.token
  sensitive   = true
}

# -----------------------------------------------------------------------------
# Deployment URLs (pratique pour les liens dans la doc)
# -----------------------------------------------------------------------------

output "deployment_summary" {
  description = "Résumé des deployments créés"
  value = {
    dev = {
      id   = astro_deployment.dev.id
      name = astro_deployment.dev.name
      url  = "https://cloud.astronomer.io/${astro_workspace.main.id}/deployments/${astro_deployment.dev.id}"
    }
    qa = {
      id   = astro_deployment.qa.id
      name = astro_deployment.qa.name
      url  = "https://cloud.astronomer.io/${astro_workspace.main.id}/deployments/${astro_deployment.qa.id}"
    }
    prod = {
      id   = astro_deployment.prod.id
      name = astro_deployment.prod.name
      url  = "https://cloud.astronomer.io/${astro_workspace.main.id}/deployments/${astro_deployment.prod.id}"
    }
  }
}
