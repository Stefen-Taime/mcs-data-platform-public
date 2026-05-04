variable "name" {
  description = "Nom de l'external volume (ex: MCS_ICEBERG_VOLUME)"
  type        = string
}

variable "comment" {
  description = "Commentaire descriptif"
  type        = string
  default     = ""
}

variable "allow_writes" {
  description = "Si true, Snowflake peut écrire (Snowflake-managed Iceberg). Si false, read-only (externally managed)."
  type        = bool
  default     = true
}

variable "storage_location_name" {
  description = "Nom logique du storage location (ex: 'mcs-iceberg-us-east-1')"
  type        = string
}

variable "storage_base_url" {
  description = "URL S3 de base. Format : s3://<bucket-name>/"
  type        = string

  validation {
    condition     = can(regex("^s3://[a-z0-9][a-z0-9-]*[a-z0-9]/", var.storage_base_url))
    error_message = "storage_base_url doit être au format s3://<bucket>/ (lowercase, no dots, ends with /)."
  }
}

variable "aws_role_arn" {
  description = "ARN du rôle IAM AWS que Snowflake assume. Vient de l'output de 01-aws."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:role/", var.aws_role_arn))
    error_message = "aws_role_arn doit être un ARN IAM role valide."
  }
}

variable "aws_external_id" {
  description = "External ID utilisé dans la trust policy. Doit matcher la valeur de 01-aws."
  type        = string
  sensitive   = true
}

variable "kms_key_id" {
  description = "ARN de la clé KMS (optionnel). Si fourni, force AWS_SSE_KMS."
  type        = string
  default     = null
}
