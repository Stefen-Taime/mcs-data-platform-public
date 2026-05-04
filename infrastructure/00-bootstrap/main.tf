# =============================================================================
# Bootstrap : S3 backend + DynamoDB lock table
# =============================================================================
# Ce module est lancé UNE SEULE FOIS au début du projet.
# Il crée l'infrastructure nécessaire pour stocker le state des autres modules
# Terraform de manière sécurisée (encryption + versioning + locking).
#
# Pourquoi un bootstrap séparé ?
# - Chicken & egg : on ne peut pas utiliser un backend S3 qui n'existe pas encore.
# - Solution : créer le backend avec un state local, puis migrer vers S3.
#
# Source officielle :
# https://developer.hashicorp.com/terraform/language/backend/s3
# =============================================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Bootstrap utilise un state LOCAL.
  # Une fois ce module appliqué, on migre les autres modules vers le backend S3.
  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "mcs-data-platform"
      Environment = "shared"
      ManagedBy   = "terraform"
      Module      = "00-bootstrap"
      Owner       = "stefen.taime"
    }
  }
}

# -----------------------------------------------------------------------------
# S3 bucket pour le state Terraform
# -----------------------------------------------------------------------------
# Best practices appliquées :
# - Versioning activé : permet de récupérer un state corrompu ou écrasé
# - Encryption AES-256 server-side
# - Public access bloqué complètement
# - Suppression du bucket protégée (force_destroy = false en prod)
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "terraform_state" {
  bucket        = "${var.project_name}-tf-state-${var.aws_region}"
  force_destroy = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Politique pour empêcher l'upload de fichiers non-encryptés
resource "aws_s3_bucket_policy" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyUnencryptedObjectUploads"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.terraform_state.arn}/*"
        Condition = {
          StringNotEquals = {
            "s3:x-amz-server-side-encryption" = "AES256"
          }
        }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.terraform_state.arn,
          "${aws_s3_bucket.terraform_state.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# DynamoDB table pour le state locking
# -----------------------------------------------------------------------------
# Empêche que 2 personnes/processus modifient l'infra en même temps.
# Sans cette table, Terraform pourrait corrompre le state lors d'applies concurrents.
# -----------------------------------------------------------------------------
resource "aws_dynamodb_table" "terraform_lock" {
  name         = "${var.project_name}-tf-lock"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  server_side_encryption {
    enabled = true
  }
}
