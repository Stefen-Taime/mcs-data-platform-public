# =============================================================================
# Module : KMS key (réutilisable)
# =============================================================================
# Crée une clé KMS symétrique avec rotation automatique annuelle activée.
# Best practice : key rotation = mandatory pour SOC2, ISO27001, PCI-DSS.
# =============================================================================

resource "aws_kms_key" "this" {
  description             = var.description
  deletion_window_in_days = var.deletion_window_in_days
  enable_key_rotation     = true
  key_usage               = "ENCRYPT_DECRYPT"

  policy = var.policy != null ? var.policy : data.aws_iam_policy_document.default.json

  tags = var.tags
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.alias_name}"
  target_key_id = aws_kms_key.this.key_id
}

# Politique par défaut : permet à l'account root de gérer la clé
data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "default" {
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
}
