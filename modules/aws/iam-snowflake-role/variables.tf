variable "role_name" {
  description = "Nom du rôle IAM. Convention : 'mcs-snowflake-iceberg-role'"
  type        = string
}

variable "s3_bucket_arns" {
  description = "Liste des ARNs S3 buckets que Snowflake doit pouvoir accéder"
  type        = list(string)

  validation {
    condition     = length(var.s3_bucket_arns) > 0
    error_message = "Au moins un bucket ARN doit être fourni."
  }
}

variable "kms_key_arn" {
  description = "ARN de la clé KMS utilisée pour chiffrer les buckets (si applicable)"
  type        = string
  default     = null
}

variable "external_id" {
  description = "External ID utilisé pour sécuriser l'assume role (anti confused-deputy). Doit matcher la valeur fournie au CREATE EXTERNAL VOLUME Snowflake."
  type        = string

  validation {
    condition     = length(var.external_id) >= 8
    error_message = "L'external_id doit faire au moins 8 caractères."
  }
}

variable "snowflake_iam_user_arn" {
  description = "ARN de l'IAM user Snowflake (récupéré via DESCRIBE EXTERNAL VOLUME). Null au premier apply, valeur réelle au deuxième apply."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags à appliquer aux resources IAM"
  type        = map(string)
  default     = {}
}
