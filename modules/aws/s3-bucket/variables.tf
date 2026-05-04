variable "bucket_name" {
  description = "Nom du bucket S3. Doit être globalement unique. Pas de dots si tu prévois l'utiliser comme external volume Snowflake Iceberg."
  type        = string

  validation {
    condition     = !can(regex("\\.", var.bucket_name))
    error_message = "Le nom du bucket ne doit pas contenir de dots (.) — incompatible avec Snowflake external volumes."
  }
}

variable "force_destroy" {
  description = "Si true, le bucket peut être détruit même s'il contient des objets. Pour PROD : false."
  type        = bool
  default     = false
}

variable "enable_versioning" {
  description = "Active le versioning sur le bucket"
  type        = bool
  default     = true
}

variable "kms_key_arn" {
  description = "ARN de la clé KMS pour l'encryption. Si null, utilise AES-256 (SSE-S3)."
  type        = string
  default     = null
}

variable "enforce_secure_transport" {
  description = "Si true, ajoute une bucket policy qui deny les requêtes non-HTTPS"
  type        = bool
  default     = true
}

variable "lifecycle_rules" {
  description = "Liste de lifecycle rules à appliquer au bucket"
  type = list(object({
    id              = string
    enabled         = bool
    prefix          = optional(string, "")
    expiration_days = optional(number, null)
    transitions = optional(list(object({
      days          = number
      storage_class = string
    })), [])
    noncurrent_version_expiration_days = optional(number, null)
  }))
  default = []
}

variable "tags" {
  description = "Tags à appliquer au bucket"
  type        = map(string)
  default     = {}
}
