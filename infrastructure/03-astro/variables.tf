# =============================================================================
# Variables pour Phase 5 : Astro Deployments
# =============================================================================

variable "astro_organization_id" {
  description = "ID de l'organisation Astro. Trouvable dans l'URL de l'Astro UI : app.astronomer.io/orgs/<ORG_ID>"
  type        = string

  validation {
    condition     = length(var.astro_organization_id) > 10
    error_message = "astro_organization_id semble trop court pour être valide."
  }
}

variable "project_name" {
  description = "Nom du projet (préfixe pour les ressources)"
  type        = string
  default     = "mcs"
}

variable "astro_runtime_version" {
  description = "Version d'Astro Runtime à utiliser. Doit matcher la base image dans Dockerfile."
  type        = string
  default     = "13.0.0" # Runtime 13.x = basé sur Airflow 3.x (2025+)
}

variable "cloud_provider" {
  description = "Cloud provider pour les deployments STANDARD"
  type        = string
  default     = "AWS"

  validation {
    condition     = contains(["AWS", "GCP", "AZURE"], var.cloud_provider)
    error_message = "cloud_provider doit être AWS, GCP ou AZURE."
  }
}

variable "region" {
  description = "Région cloud pour les deployments"
  type        = string
  default     = "us-east-1"
}

variable "contact_emails" {
  description = "Emails de contact pour les alertes deployment"
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Snowflake connection (consommée par Airflow via env vars sécurisées)
# -----------------------------------------------------------------------------
variable "snowflake_account" {
  description = "Compte Snowflake (format <org>-<account>)"
  type        = string
  sensitive   = true
}

variable "snowflake_user" {
  description = "User Snowflake pour Airflow (= MCS_AIRFLOW_SVC créé en Phase 1B)"
  type        = string
  default     = "MCS_AIRFLOW_SVC"
}

variable "snowflake_private_key_b64" {
  description = "Clé privée RSA en base64 (le contenu de airflow_svc_key.p8 base64-encoded). Utilisée par Airflow pour l'auth JWT."
  type        = string
  sensitive   = true
}
