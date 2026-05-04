# =============================================================================
# External Volume Iceberg
# =============================================================================
# Pointe vers le bucket S3 créé en 01-aws (mcs-poc-iceberg-data-us-east-1).
# Utilise les outputs de 01-aws via terraform_remote_state.
#
# IMPORTANT : pour le 2-step apply :
# - 1er apply : crée le external volume avec l'IAM role ARN de 01-aws
# - Récupère snowflake_iam_user_arn depuis l'output ci-dessous
# - Met à jour 01-aws/terraform.tfvars avec cette valeur
# - 2e apply de 01-aws : la trust policy IAM se met à jour
# =============================================================================

module "external_volume" {
  source = "../../modules/snowflake/external-volume"

  providers = {
    snowflake = snowflake.accountadmin
  }

  name    = "MCS_ICEBERG_VOLUME"
  comment = "External volume pour Iceberg tables (Snowflake-managed) - mcs-data-platform"

  allow_writes = true # Snowflake-managed = peut écrire

  storage_location_name = "mcs-iceberg-${var.aws_region}"
  storage_base_url      = "s3://${data.terraform_remote_state.aws.outputs.iceberg_bucket_name}/"

  aws_role_arn    = data.terraform_remote_state.aws.outputs.snowflake_iam_role_arn
  aws_external_id = var.snowflake_external_id

  kms_key_id = data.terraform_remote_state.aws.outputs.kms_key_arn
}
