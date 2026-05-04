variable "aws_region" {
  description = "AWS region pour tous les resources"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Nom du projet, utilisé comme prefix pour les resources nommés"
  type        = string
  default     = "mcs-data-platform"
}
