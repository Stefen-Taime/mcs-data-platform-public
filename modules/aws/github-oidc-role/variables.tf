variable "role_name" {
  description = "Nom du IAM role créé"
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9_+=,.@-]+$", var.role_name))
    error_message = "role_name doit matcher le pattern IAM standard."
  }
}

variable "github_org" {
  description = "Organisation ou username GitHub propriétaire du repo"
  type        = string
}

variable "github_repo" {
  description = "Nom du repo GitHub"
  type        = string
}

variable "allowed_branches" {
  description = "Liste des branches qui peuvent assume le role (ex: [\"main\", \"dev\"])"
  type        = list(string)
  default     = ["main"]
}

variable "allowed_pr_refs" {
  description = "Si true, permet l'assume sur les PR refs (pull_request trigger). Important pour Slim CI."
  type        = bool
  default     = false
}

variable "allowed_environments" {
  description = "Liste des GitHub Environments autorisés à assumer le rôle OIDC (ex: [\"qa\", \"production\"])."
  type        = list(string)
  default     = []
}

variable "s3_bucket_arns_read_write" {
  description = "Liste des ARNs de buckets S3 sur lesquels donner R/W"
  type        = list(string)
  default     = []
}

variable "kms_key_arn" {
  description = "ARN de la KMS key à grant pour décrypter les objets S3"
  type        = string
}

variable "tags" {
  description = "Tags AWS standard"
  type        = map(string)
  default     = {}
}
