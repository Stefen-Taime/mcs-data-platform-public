# =============================================================================
# Module : IAM role pour Snowflake (Iceberg external volume)
# =============================================================================
# Ce module crée le rôle IAM que Snowflake assume pour accéder à S3 (Iceberg).
#
# IMPORTANT — Pattern "2-step apply" :
# ------------------------------------
# La trust policy de ce rôle doit autoriser un IAM user spécifique de Snowflake.
# Cet user est créé dynamiquement par Snowflake quand on fait CREATE EXTERNAL VOLUME.
# On ne le connaît donc PAS au premier apply.
#
# Workflow :
# 1. Premier apply : crée le rôle avec une trust policy "placeholder"
#    (qui autorise temporairement l'account root à assumer le rôle).
# 2. Crée l'external volume Snowflake (dans 02-snowflake).
# 3. Récupère STORAGE_AWS_IAM_USER_ARN via DESCRIBE EXTERNAL VOLUME.
# 4. Met à jour terraform.tfvars avec snowflake_iam_user_arn = "<arn>".
# 5. Deuxième apply : la trust policy se met à jour avec le vrai ARN.
#
# Sources officielles :
# - https://docs.snowflake.com/en/user-guide/tables-iceberg-configure-external-volume-s3
# - https://github.com/featureform/terraforming-snowflake-external-volumes
# =============================================================================

data "aws_caller_identity" "current" {}

# -----------------------------------------------------------------------------
# IAM policy : permissions sur le bucket S3
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "snowflake_s3_access" {
  # Permissions niveau objet
  statement {
    sid    = "ObjectLevelOperations"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:DeleteObjectVersion",
    ]
    resources = [for arn in var.s3_bucket_arns : "${arn}/*"]
  }

  # Permissions niveau bucket
  statement {
    sid    = "BucketLevelOperations"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:GetBucketLocation",
    ]
    resources = var.s3_bucket_arns
  }

  # Permissions KMS (si les buckets utilisent KMS)
  dynamic "statement" {
    for_each = var.kms_key_arn != null ? [1] : []
    content {
      sid    = "KmsAccess"
      effect = "Allow"
      actions = [
        "kms:Decrypt",
        "kms:Encrypt",
        "kms:GenerateDataKey",
        "kms:DescribeKey",
      ]
      resources = [var.kms_key_arn]
    }
  }
}

resource "aws_iam_policy" "snowflake_s3_access" {
  name        = "${var.role_name}-policy"
  description = "Allow Snowflake to access S3 buckets for Iceberg external volume"
  policy      = data.aws_iam_policy_document.snowflake_s3_access.json

  tags = var.tags
}

# -----------------------------------------------------------------------------
# Trust policy : qui peut assume le rôle
# -----------------------------------------------------------------------------
# Au premier apply : l'account root (placeholder).
# Au deuxième apply (après avoir récupéré l'ARN Snowflake) : l'IAM user Snowflake.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "trust_policy" {
  statement {
    sid     = "SnowflakeAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type = "AWS"
      identifiers = [
        # Premier apply : placeholder = account root
        # Deuxième apply : remplacé par le vrai IAM user Snowflake
        var.snowflake_iam_user_arn != null ? var.snowflake_iam_user_arn : "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
      ]
    }

    # External ID : empêche les attaques "confused deputy"
    # Snowflake doit fournir cet ID quand il assume le rôle
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.external_id]
    }
  }
}

resource "aws_iam_role" "snowflake" {
  name                 = var.role_name
  description          = "Role assumed by Snowflake to access S3 (Iceberg external volume)"
  assume_role_policy   = data.aws_iam_policy_document.trust_policy.json
  max_session_duration = 3600

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "snowflake" {
  role       = aws_iam_role.snowflake.name
  policy_arn = aws_iam_policy.snowflake_s3_access.arn
}
