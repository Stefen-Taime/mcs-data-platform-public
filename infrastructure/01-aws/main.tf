# =============================================================================
# Phase 1A : Provisioning AWS pour mcs-data-platform
# =============================================================================
# Crée :
# - 2 buckets S3 :
#     * mcs-poc-iceberg-data-us-east-1   (stockage des Iceberg tables)
#     * mcs-poc-landing-zone-us-east-1   (CSV/JSON depuis le repo open-source-data)
# - 1 clé KMS pour le chiffrement des buckets
# - 1 rôle IAM que Snowflake assume pour accéder aux buckets
#
# Pré-requis : 00-bootstrap doit avoir été exécuté.
# =============================================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.43"
    }
  }

  backend "s3" {
    bucket         = "mcs-data-platform-tf-state-us-east-1"
    key            = "01-aws/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "mcs-data-platform-tf-lock"
    encrypt        = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "mcs-data-platform"
      Environment = var.environment
      ManagedBy   = "terraform"
      Module      = "01-aws"
      Owner       = "stefen.taime"
    }
  }
}

data "aws_caller_identity" "current" {}

# -----------------------------------------------------------------------------
# Locals : noms calculés
# -----------------------------------------------------------------------------
locals {
  # ⚠️ IMPORTANT : pas de dots dans les noms (incompatible Snowflake external volume)
  iceberg_bucket_name          = "mcs-${var.environment}-iceberg-data-${var.aws_region}"
  landing_bucket_name          = "mcs-${var.environment}-landing-zone-${var.aws_region}"
  s3_dbt_artifacts_bucket_name = "mcs-${var.environment}-dbt-artifacts-${var.aws_region}"
  kms_alias                    = "mcs-${var.environment}-data-key"
  iam_role_name                = "mcs-${var.environment}-snowflake-iceberg-role"

  common_tags = {
    Project     = "mcs-data-platform"
    Environment = var.environment
  }
}

data "aws_iam_policy_document" "kms_key_policy" {
  statement {
    sid    = "EnableRootAccess"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }

    actions   = ["kms:*"]
    resources = ["*"]
  }

  statement {
    sid    = "AllowCloudFrontStaticHostingDecrypt"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
    ]

    resources = ["*"]

    condition {
      test     = "ArnLike"
      variable = "AWS:SourceArn"
      values   = ["arn:aws:cloudfront::${data.aws_caller_identity.current.account_id}:distribution/*"]
    }
  }
}

# -----------------------------------------------------------------------------
# KMS key (partagée entre les 2 buckets)
# -----------------------------------------------------------------------------
module "kms" {
  source = "../../modules/aws/kms-key"

  description             = "KMS key for mcs-data-platform S3 buckets (${var.environment})"
  alias_name              = local.kms_alias
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.kms_key_policy.json

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# S3 bucket : Iceberg data (RAW layer Snowflake)
# -----------------------------------------------------------------------------
# Stocke les fichiers Parquet + manifestes des Iceberg tables managed par Snowflake.
# Lifecycle : pas de transition automatique, Snowflake gère la compaction.
# -----------------------------------------------------------------------------
module "s3_iceberg" {
  source = "../../modules/aws/s3-bucket"

  bucket_name              = local.iceberg_bucket_name
  enable_versioning        = true
  kms_key_arn              = module.kms.key_arn
  enforce_secure_transport = true
  force_destroy            = var.allow_bucket_destroy

  lifecycle_rules = [
    {
      id      = "expire-old-versions"
      enabled = true
      # Snowflake gère les snapshots Iceberg, on peut purger les anciennes versions S3 après 30j
      noncurrent_version_expiration_days = 30
    }
  ]

  tags = merge(local.common_tags, {
    Purpose = "iceberg-storage"
  })
}

# -----------------------------------------------------------------------------
# S3 bucket : Landing zone (fichiers source CSV/JSON)
# -----------------------------------------------------------------------------
# Stocke les fichiers téléchargés depuis github.com/Stefen-Taime/open-source-data.
# Lifecycle : transition vers Standard-IA après 90j, expiration après 365j.
# -----------------------------------------------------------------------------
module "s3_landing" {
  source = "../../modules/aws/s3-bucket"

  bucket_name              = local.landing_bucket_name
  enable_versioning        = true
  kms_key_arn              = module.kms.key_arn
  enforce_secure_transport = true
  force_destroy            = var.allow_bucket_destroy

  lifecycle_rules = [
    {
      id      = "transition-and-expire"
      enabled = true
      transitions = [
        {
          days          = 90
          storage_class = "STANDARD_IA"
        },
        {
          days          = 180
          storage_class = "GLACIER"
        }
      ]
      expiration_days                    = 365
      noncurrent_version_expiration_days = 30
    }
  ]

  tags = merge(local.common_tags, {
    Purpose = "landing-zone"
  })
}

# -----------------------------------------------------------------------------
# IAM role pour Snowflake (Iceberg external volume)
# -----------------------------------------------------------------------------
# Voir le commentaire dans le module : pattern 2-step apply.
# - 1er apply : snowflake_iam_user_arn = null → trust policy = account root
# - 2e apply : snowflake_iam_user_arn = "<arn récupéré via DESCRIBE EXTERNAL VOLUME>"
# -----------------------------------------------------------------------------
module "snowflake_iam_role" {
  source = "../../modules/aws/iam-snowflake-role"

  role_name = local.iam_role_name

  s3_bucket_arns = [
    module.s3_iceberg.bucket_arn,
    module.s3_landing.bucket_arn,
  ]

  kms_key_arn = module.kms.key_arn
  external_id = var.snowflake_external_id

  # Au premier apply, laisser null. Au deuxième, fournir l'ARN récupéré.
  snowflake_iam_user_arn = var.snowflake_iam_user_arn

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Bucket S3 pour les artifacts dbt (manifest.json, catalog.json)
# -----------------------------------------------------------------------------
# Persiste le manifest.json de prod pour permettre le Slim CI :
# - Phase 4 : la CI download s3://.../prod/manifest.json pour state:modified+
# - Le workflow dbt_deploy_prod.yml upload le nouveau manifest après chaque deploy
#
# Versioning activé : si on push un mauvais manifest, on peut rollback.
# Lifecycle : on garde 30 jours de versions, après on prune.
# -----------------------------------------------------------------------------
module "s3_dbt_artifacts" {
  source = "../../modules/aws/s3-bucket"

  bucket_name              = local.s3_dbt_artifacts_bucket_name
  kms_key_arn              = module.kms.key_arn
  enforce_secure_transport = false

  enable_versioning = true
  force_destroy     = var.allow_bucket_destroy

  lifecycle_rules = [
    {
      id      = "expire-old-versions"
      enabled = true

      noncurrent_version_expiration_days     = 30
      abort_incomplete_multipart_upload_days = 7
    }
  ]

  tags = merge(local.common_tags, {
    Purpose = "dbt-artifacts"
  })
}

# -----------------------------------------------------------------------------
# GitHub Actions OIDC Provider + IAM Role
# -----------------------------------------------------------------------------
# Best practice 2026 : pas de long-lived AWS keys dans GitHub Secrets.
# On utilise OpenID Connect : GitHub Actions présente un JWT signé par GitHub,
# AWS le valide via le provider OIDC, et émet des credentials temporaires.
#
# Ref : https://docs.github.com/en/actions/deployment/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services
# -----------------------------------------------------------------------------
module "github_actions_oidc" {
  source = "../../modules/aws/github-oidc-role"

  role_name        = "${var.project_name}-github-actions-${var.environment}"
  github_org       = var.github_org
  github_repo      = var.github_repo
  allowed_branches = ["main", "dev"]
  allowed_pr_refs  = true # Permet le trigger sur les PR
  allowed_environments = [
    "qa",
    "production",
  ]

  # Permissions minimales : R/W sur le bucket dbt-artifacts seulement
  s3_bucket_arns_read_write = [
    module.s3_dbt_artifacts.bucket_arn,
  ]

  kms_key_arn = module.kms.key_arn

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# CloudFront distributions pour dbt docs + Elementary report (Phase 8)
# -----------------------------------------------------------------------------
# Sert les contenus statiques générés par les workflows dbt_docs_publish.yml
# et elementary_observability.yml.
#
# 2 distributions séparées pour permettre des configs/auth différentes plus tard.
# -----------------------------------------------------------------------------

# dbt docs (lineage + catalog interactif)
module "cloudfront_dbt_docs" {
  count  = var.enable_static_hosting ? 1 : 0
  source = "../../modules/aws/cloudfront-static-site"

  distribution_name              = "${var.project_name}-dbt-docs-${var.environment}"
  s3_bucket_name                 = module.s3_dbt_artifacts.bucket_name
  s3_bucket_arn                  = module.s3_dbt_artifacts.bucket_arn
  s3_bucket_regional_domain_name = module.s3_dbt_artifacts.bucket_regional_domain_name
  s3_path_prefix                 = "docs"

  tags = merge(local.common_tags, {
    Purpose = "dbt-docs-hosting"
  })
}

# Elementary observability report
module "cloudfront_elementary" {
  count  = var.enable_static_hosting ? 1 : 0
  source = "../../modules/aws/cloudfront-static-site"

  distribution_name              = "${var.project_name}-elementary-${var.environment}"
  s3_bucket_name                 = module.s3_dbt_artifacts.bucket_name
  s3_bucket_arn                  = module.s3_dbt_artifacts.bucket_arn
  s3_bucket_regional_domain_name = module.s3_dbt_artifacts.bucket_regional_domain_name
  s3_path_prefix                 = "elementary"

  tags = merge(local.common_tags, {
    Purpose = "elementary-observability"
  })
}

# -----------------------------------------------------------------------------
# Bucket policy : autorise les 2 CloudFront distributions à read le bucket
# -----------------------------------------------------------------------------
# The generic S3 module can also manage a bucket policy, but S3 allows only one
# policy document per bucket. Keep this bucket's policy consolidated here so the
# CloudFront allow statements are not overwritten by the secure-transport deny.
data "aws_iam_policy_document" "dbt_artifacts_bucket_policy" {
  statement {
    sid    = "DenyInsecureTransport"
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = ["s3:*"]

    resources = [
      module.s3_dbt_artifacts.bucket_arn,
      "${module.s3_dbt_artifacts.bucket_arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  dynamic "statement" {
    for_each = var.enable_static_hosting ? {
      AllowCloudFrontDbtDocs = {
        distribution_arn = module.cloudfront_dbt_docs[0].distribution_arn
        path_prefix      = "docs"
      }
      AllowCloudFrontElementary = {
        distribution_arn = module.cloudfront_elementary[0].distribution_arn
        path_prefix      = "elementary"
      }
    } : {}

    content {
      sid    = statement.key
      effect = "Allow"

      principals {
        type        = "Service"
        identifiers = ["cloudfront.amazonaws.com"]
      }

      actions   = ["s3:GetObject"]
      resources = ["${module.s3_dbt_artifacts.bucket_arn}/${statement.value.path_prefix}/*"]

      condition {
        test     = "StringEquals"
        variable = "AWS:SourceArn"
        values   = [statement.value.distribution_arn]
      }
    }
  }
}

resource "aws_s3_bucket_policy" "dbt_artifacts_cloudfront" {
  count  = 1
  bucket = module.s3_dbt_artifacts.bucket_name

  policy = data.aws_iam_policy_document.dbt_artifacts_bucket_policy.json
}
