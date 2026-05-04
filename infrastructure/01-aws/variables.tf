variable "project_name" {
  description = "Nom du projet, utilisé comme préfixe dans les noms de ressources."
  type        = string
  default     = "mcs-data-platform"
}

variable "aws_region" {
  description = "AWS region (doit matcher la région du compte Snowflake)"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Nom de l'environnement (ex: poc, dev, prod). Utilisé dans les noms de ressources."
  type        = string
  default     = "poc"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*$", var.environment))
    error_message = "environment doit être en lowercase, alphanumeric + dashes seulement."
  }
}

variable "snowflake_external_id" {
  description = "External ID utilisé dans la trust policy IAM. Doit matcher la valeur fournie au CREATE EXTERNAL VOLUME Snowflake. Génère une valeur aléatoire et garde-la secrète."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.snowflake_external_id) >= 16
    error_message = "snowflake_external_id doit faire au moins 16 caractères."
  }
}

variable "snowflake_iam_user_arn" {
  description = "ARN de l'IAM user Snowflake pour l'external volume Iceberg. Récupéré via DESCRIBE EXTERNAL VOLUME après le premier apply de 02-snowflake. Laisser null au premier apply de 01-aws."
  type        = string
  default     = null
}

variable "allow_bucket_destroy" {
  description = "Si true, permet de détruire les buckets même s'ils contiennent des objets. À mettre à false en prod."
  type        = bool
  default     = true # POC : true. PROD : false.
}

# -----------------------------------------------------------------------------
# Variables pour Phase 4 : GitHub Actions OIDC
# -----------------------------------------------------------------------------

variable "github_org" {
  description = "Organisation ou username GitHub propriétaire du repo. Utilisé pour scope les credentials OIDC."
  type        = string
  default     = "Stefen-Taime"
}

variable "github_repo" {
  description = "Nom du repo GitHub qui héberge le code. Utilisé pour scope les credentials OIDC."
  type        = string
  default     = "mcs-data-platform"
}

# -----------------------------------------------------------------------------
# Phase 8 : Static hosting (dbt docs + Elementary report via CloudFront)
# -----------------------------------------------------------------------------
variable "enable_static_hosting" {
  description = "Si true, déploie les CloudFront distributions pour dbt docs + Elementary report."
  type        = bool
  default     = true
}
