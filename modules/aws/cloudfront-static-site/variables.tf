variable "distribution_name" {
  description = "Nom de la distribution (utilisé pour les tags + comments)"
  type        = string
}

variable "s3_bucket_name" {
  description = "Nom du bucket S3 source"
  type        = string
}

variable "s3_bucket_arn" {
  description = "ARN du bucket S3 source"
  type        = string
}

variable "s3_bucket_regional_domain_name" {
  description = "Regional domain name du bucket S3 (ex: bucket.s3.us-east-1.amazonaws.com)"
  type        = string
}

variable "s3_path_prefix" {
  description = "Prefix dans le bucket à servir (ex: 'docs' pour servir s3://bucket/docs/)"
  type        = string
}

variable "custom_domains" {
  description = "Liste de domains custom (ex: ['data-docs.mcsedition.com']). Vide = utiliser la URL CloudFront default."
  type        = list(string)
  default     = []
}

variable "acm_certificate_arn" {
  description = "ARN du certificate ACM (region us-east-1) pour les custom domains. Null = utilise le cert CloudFront default."
  type        = string
  default     = null
}

variable "basic_auth_lambda_arn" {
  description = "ARN d'un Lambda@Edge pour basic HTTP auth. Null = pas d'auth (public)."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags AWS"
  type        = map(string)
  default     = {}
}
