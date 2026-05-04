variable "description" {
  description = "Description de la clé KMS (visible dans la console AWS)"
  type        = string
}

variable "alias_name" {
  description = "Alias de la clé (sans le préfixe 'alias/'). Ex: 'mcs-iceberg-data-key'"
  type        = string
}

variable "deletion_window_in_days" {
  description = "Délai avant suppression définitive après destroy (entre 7 et 30 jours)"
  type        = number
  default     = 30

  validation {
    condition     = var.deletion_window_in_days >= 7 && var.deletion_window_in_days <= 30
    error_message = "deletion_window_in_days doit être entre 7 et 30."
  }
}

variable "policy" {
  description = "Politique JSON personnalisée. Si null, utilise la politique par défaut (root access)."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags à appliquer à la clé"
  type        = map(string)
  default     = {}
}
