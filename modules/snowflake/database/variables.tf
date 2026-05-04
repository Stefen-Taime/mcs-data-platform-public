variable "name" {
  description = "Nom de la database (ex: MCS_DEV_DWH)"
  type        = string
}

variable "comment" {
  description = "Commentaire descriptif"
  type        = string
  default     = ""
}

variable "data_retention_time_in_days" {
  description = "Time travel en jours. Standard ed: 1, Enterprise: 1-90. Recommandé : 1 pour DEV/QA, 30 pour PROD."
  type        = number
  default     = 1

  validation {
    condition     = var.data_retention_time_in_days >= 0 && var.data_retention_time_in_days <= 90
    error_message = "data_retention_time_in_days doit être entre 0 et 90."
  }
}

variable "max_data_extension_time_in_days" {
  description = "Délai max pour étendre le time travel automatiquement"
  type        = number
  default     = 14
}

variable "external_volume_name" {
  description = "Nom de l'external volume Iceberg (optionnel). Si setté, devient le default pour toutes les Iceberg tables de la db."
  type        = string
  default     = null
}

variable "catalog_name" {
  description = "Nom du catalogue Iceberg (optionnel)"
  type        = string
  default     = null
}

variable "is_transient" {
  description = "Si true, pas de fail-safe (économie de stockage). Pour POC = ok, pour prod = false."
  type        = bool
  default     = false
}
