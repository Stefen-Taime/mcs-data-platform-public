variable "name" {
  description = "Nom du service user (ex: MCS_DBT_SVC)"
  type        = string

  validation {
    condition     = can(regex("_SVC$", var.name))
    error_message = "Convention : les service users doivent finir par _SVC pour être identifiables."
  }
}

variable "comment" {
  description = "Commentaire descriptif"
  type        = string
  default     = ""
}

variable "rsa_public_key" {
  description = "Clé publique RSA (sans header/footer/newlines)"
  type        = string
  sensitive   = true
}

variable "rsa_public_key_2" {
  description = "Deuxième clé RSA (pour rotation sans downtime). Optionnel."
  type        = string
  sensitive   = true
  default     = null
}

variable "default_warehouse" {
  description = "Warehouse par défaut. Le user doit avoir USAGE dessus."
  type        = string
  default     = null
}

variable "default_role" {
  description = "Rôle par défaut quand le user se connecte. Le user doit avoir ce rôle granted."
  type        = string
  default     = null
}

variable "default_namespace" {
  description = "Namespace par défaut (database.schema)"
  type        = string
  default     = null
}

variable "email" {
  description = "Email du user (pour les notifications). Optionnel pour les service users."
  type        = string
  default     = null
}
