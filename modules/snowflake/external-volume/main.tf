# =============================================================================
# Module : Snowflake external volume pour Iceberg (S3)
# =============================================================================
# Crée un external volume pointant vers un bucket S3, utilisé par les
# Iceberg tables managed by Snowflake.
#
# Pattern 2-step apply :
# ----------------------
# 1. Premier apply (ici, dans 02-snowflake) : crée le external volume.
#    Snowflake génère automatiquement un IAM user dans son compte AWS.
# 2. On récupère l'ARN de cet IAM user via DESCRIBE EXTERNAL VOLUME.
# 3. On met à jour la trust policy du IAM role AWS (dans 01-aws) avec cet ARN.
# 4. Second apply de 01-aws : la trust policy se met à jour.
# 5. Validation : SYSTEM$VERIFY_EXTERNAL_VOLUME() doit retourner true.
#
# Source : https://docs.snowflake.com/en/user-guide/tables-iceberg-configure-external-volume-s3
# =============================================================================

resource "snowflake_external_volume" "this" {
  name    = var.name
  comment = var.comment

  # ALLOW_WRITES = true permet à Snowflake d'écrire (Snowflake-managed Iceberg)
  # ALLOW_WRITES = false force read-only (externally managed Iceberg)
  allow_writes = var.allow_writes

  storage_location {
    storage_location_name   = var.storage_location_name
    storage_provider        = "S3"
    storage_base_url        = var.storage_base_url
    storage_aws_role_arn    = var.aws_role_arn
    storage_aws_external_id = var.aws_external_id

    # Note: encryption block removed - not supported in snowflakedb/snowflake v2.x.
    # KMS encryption is handled at the S3 bucket level (default SSE-KMS via bucket policy).
  }
}
