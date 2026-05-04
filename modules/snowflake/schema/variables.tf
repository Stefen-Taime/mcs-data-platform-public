variable "database_name" {
  description = "Nom de la database parent"
  type        = string
}

variable "name" {
  description = "Nom du schema (ex: LND, RAW, STG, INT, MRT). Pas de préfixe env."
  type        = string
}

variable "comment" {
  description = "Commentaire descriptif"
  type        = string
  default     = ""
}

variable "external_volume_name" {
  description = "Override de l'external volume hérité de la db parent (optionnel)"
  type        = string
  default     = null
}

variable "data_retention_time_in_days" {
  description = "Override du time travel hérité de la db parent (optionnel)"
  type        = number
  default     = 1
}

variable "max_data_extension_time_in_days" {
  description = "Override max data extension"
  type        = number
  default     = 14
}

variable "is_transient" {
  description = "Schéma transient (pas de fail-safe)"
  type        = bool
  default     = false
}
