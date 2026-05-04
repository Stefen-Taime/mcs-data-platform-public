# =============================================================================
# Module : github-oidc-role
# =============================================================================
# Crée :
# - 1 OIDC Provider AWS pour token.actions.githubusercontent.com
# - 1 IAM Role assumable par GitHub Actions via OIDC
# - 1 Policy attachée pour S3 R/W + KMS
#
# Usage : pas de long-lived AWS credentials dans GitHub Secrets.
# Le workflow présente un JWT GitHub, AWS le valide, émet creds temporaires.
#
# Best practice 2026 : scope le trust policy par repo/branch pour éviter qu'un
# repo compromis dans la même org puisse assume le role.
# =============================================================================

# -----------------------------------------------------------------------------
# OIDC Provider (1 seul par compte AWS, partagé entre rôles GitHub)
# -----------------------------------------------------------------------------
# Le `data` lookup permet de réutiliser le provider s'il existe déjà
# (typiquement le 1er module Terraform à créer le provider, les autres le réutilisent).
# -----------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = ["sts.amazonaws.com"]

  # Thumbprint officiel GitHub (mis à jour rarement, voir GitHub docs).
  # AWS gère ça automatiquement maintenant, mais on le fournit pour la rétrocompat.
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]

  tags = var.tags

  lifecycle {
    # Si quelqu'un d'autre a créé le provider, on évite les conflits.
    # Ne pas activer en production "vraie" : utiliser data source à la place.
    ignore_changes = [thumbprint_list]
  }
}

# -----------------------------------------------------------------------------
# IAM Role assumable par GitHub Actions
# -----------------------------------------------------------------------------
resource "aws_iam_role" "github_actions" {
  name        = var.role_name
  description = "Assumable par GitHub Actions ${var.github_org}/${var.github_repo} via OIDC"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          # Audience check : doit matcher exactement
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          # Subject check : scope par repo + branches/PRs/environments allowed
          # Format du sub : repo:<org>/<repo>:ref:refs/heads/<branch>
          # Ou pour les PRs : repo:<org>/<repo>:pull_request
          # Ou avec GitHub Environments : repo:<org>/<repo>:environment:<env>
          StringLike = {
            "token.actions.githubusercontent.com:sub" = local.allowed_subjects
          }
        }
      }
    ]
  })

  max_session_duration = 3600 # 1h, suffisant pour les CI runs

  tags = var.tags
}

locals {
  # Construit la liste des subjects allowed (branches + PRs si activé).
  branch_subjects = [
    for branch in var.allowed_branches :
    "repo:${var.github_org}/${var.github_repo}:ref:refs/heads/${branch}"
  ]

  pr_subjects = var.allowed_pr_refs ? [
    "repo:${var.github_org}/${var.github_repo}:pull_request"
  ] : []

  environment_subjects = [
    for environment in var.allowed_environments :
    "repo:${var.github_org}/${var.github_repo}:environment:${environment}"
  ]

  allowed_subjects = concat(local.branch_subjects, local.pr_subjects, local.environment_subjects)
}

# -----------------------------------------------------------------------------
# Policy : S3 R/W sur les buckets autorisés + KMS
# -----------------------------------------------------------------------------
resource "aws_iam_policy" "github_actions_s3" {
  name        = "${var.role_name}-s3-policy"
  description = "S3 R/W sur les buckets dbt-artifacts pour GitHub Actions"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "S3ListBuckets"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
          "s3:GetBucketLocation",
          "s3:GetBucketVersioning",
        ]
        Resource = var.s3_bucket_arns_read_write
      },
      {
        Sid    = "S3ReadWriteObjects"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:GetObjectVersion",
          "s3:PutObject",
          "s3:PutObjectAcl",
          "s3:DeleteObject",
          "s3:AbortMultipartUpload",
        ]
        Resource = [for arn in var.s3_bucket_arns_read_write : "${arn}/*"]
      },
      {
        Sid    = "KMSAccess"
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:GenerateDataKey",
          "kms:DescribeKey",
        ]
        Resource = [var.kms_key_arn]
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "github_actions_s3" {
  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.github_actions_s3.arn
}
