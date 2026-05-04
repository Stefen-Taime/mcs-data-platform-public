variable "name" {
  description = "Nom du warehouse (ex: MCS_DEV_DBT_WH)"
  type        = string
}

variable "comment" {
  description = "Commentaire descriptif"
  type        = string
  default     = ""
}

variable "warehouse_size" {
  description = "Taille du warehouse"
  type        = string
  default     = "XSMALL"

  validation {
    condition = contains([
      "XSMALL", "SMALL", "MEDIUM", "LARGE", "XLARGE",
      "XXLARGE", "XXXLARGE", "X4LARGE", "X5LARGE", "X6LARGE"
    ], var.warehouse_size)
    error_message = "warehouse_size doit être une taille valide Snowflake."
  }
}

variable "warehouse_type" {
  description = "Type de warehouse: STANDARD ou SNOWPARK-OPTIMIZED"
  type        = string
  default     = "STANDARD"

  validation {
    condition     = contains(["STANDARD", "SNOWPARK-OPTIMIZED"], var.warehouse_type)
    error_message = "warehouse_type doit être STANDARD ou SNOWPARK-OPTIMIZED."
  }
}

variable "auto_suspend" {
  description = "Délai en secondes avant auto-suspend. Minimum recommandé : 60. Pour BI high-concurrency : 300+."
  type        = number
  default     = 60
}

variable "auto_resume" {
  description = "Auto-resume quand une query arrive sur un warehouse suspended"
  type        = bool
  default     = true
}

variable "initially_suspended" {
  description = "Crée le warehouse en état suspended (pas de coût à la création)"
  type        = bool
  default     = true
}

variable "min_cluster_count" {
  description = "Nombre min de clusters. = 1 sauf pour BI high-concurrency."
  type        = number
  default     = 1
}

variable "max_cluster_count" {
  description = "Nombre max de clusters. > 1 pour BI multi-utilisateurs."
  type        = number
  default     = 1
}

variable "scaling_policy" {
  description = "Politique de scaling : STANDARD (responsive) ou ECONOMY (cost-saving)"
  type        = string
  default     = "STANDARD"

  validation {
    condition     = contains(["STANDARD", "ECONOMY"], var.scaling_policy)
    error_message = "scaling_policy doit être STANDARD ou ECONOMY."
  }
}

variable "statement_timeout_in_seconds" {
  description = "Timeout pour les statements (cost protection). Default : 1h."
  type        = number
  default     = 3600
}

variable "statement_queued_timeout_in_seconds" {
  description = "Timeout pour les statements en queue. Default : 1h."
  type        = number
  default     = 3600
}

variable "resource_monitor_name" {
  description = "Nom du resource monitor à attacher au warehouse (optionnel)"
  type        = string
  default     = null
}

variable "enable_query_acceleration" {
  description = "Active query acceleration (Enterprise edition only)"
  type        = bool
  default     = false
}

variable "query_acceleration_max_scale_factor" {
  description = "Multiplicateur max pour la query acceleration (1-100)"
  type        = number
  default     = 8
}
