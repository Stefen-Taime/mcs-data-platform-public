# -----------------------------------------------------------------------------
# Configuration Snowflake account
# -----------------------------------------------------------------------------
variable "snowflake_organization_name" {
  description = "Nom de l'organisation Snowflake (visible dans l'URL Snowsight)"
  type        = string
}

variable "snowflake_account_name" {
  description = "Nom du compte Snowflake (visible dans l'URL Snowsight)"
  type        = string
}

variable "snowflake_terraform_user" {
  description = "Nom du service user Terraform créé via scripts/01-snowflake-bootstrap-user.sql"
  type        = string
  default     = "MCS_TERRAFORM_SVC"
}

variable "snowflake_terraform_private_key_path" {
  description = "Chemin vers la clé privée RSA pour MCS_TERRAFORM_SVC"
  type        = string
  default     = "../../scripts/keys/terraform_svc_key.p8"
}

variable "aws_region" {
  description = "AWS region (doit matcher la région du compte Snowflake)"
  type        = string
  default     = "us-east-1"
}

# -----------------------------------------------------------------------------
# External volume (Iceberg)
# -----------------------------------------------------------------------------
variable "snowflake_external_id" {
  description = "External ID. Doit être IDENTIQUE à la valeur dans 01-aws/terraform.tfvars."
  type        = string
  sensitive   = true
}

# -----------------------------------------------------------------------------
# Resource monitors (cost guardrails)
# -----------------------------------------------------------------------------
variable "dev_credit_quota" {
  description = "Quota de crédits mensuel pour DEV (1 credit ≈ $2-4 selon edition)"
  type        = number
  default     = 50 # ~$100-200/mois max pour DEV en POC
}

variable "qa_credit_quota" {
  description = "Quota de crédits mensuel pour QA"
  type        = number
  default     = 30
}

variable "prod_credit_quota" {
  description = "Quota de crédits mensuel pour PROD"
  type        = number
  default     = 200
}

variable "notify_users" {
  description = "Liste de users à notifier quand un resource monitor atteint un seuil"
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Service users RSA public keys
# -----------------------------------------------------------------------------
variable "dbt_svc_rsa_public_key" {
  description = "Clé publique RSA pour MCS_DBT_SVC (sans header/footer/newlines)"
  type        = string
  sensitive   = true
}

variable "airflow_svc_rsa_public_key" {
  description = "Clé publique RSA pour MCS_AIRFLOW_SVC (sans header/footer/newlines)"
  type        = string
  sensitive   = true
}

# -----------------------------------------------------------------------------
# Human user (toi)
# -----------------------------------------------------------------------------
variable "human_user_name" {
  description = "Nom du human user (login Snowflake)"
  type        = string
  default     = "STAIME"
}

variable "human_user_login" {
  description = "Login name (peut être différent du name)"
  type        = string
  default     = "stefen.taime"
}

variable "human_user_email" {
  description = "Email du human user"
  type        = string
}

variable "human_user_display_name" {
  description = "Nom d'affichage du user"
  type        = string
  default     = "Stefen Taime"
}

variable "human_user_initial_password" {
  description = "Password temporaire (doit être changé à la 1ère connexion). Génère avec : openssl rand -base64 24"
  type        = string
  sensitive   = true
}
