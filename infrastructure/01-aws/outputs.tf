# Ces outputs sont utilisés par 02-snowflake pour configurer le external volume.

output "iceberg_bucket_name" {
  description = "Nom du bucket S3 pour les Iceberg tables"
  value       = module.s3_iceberg.bucket_id
}

output "iceberg_bucket_arn" {
  description = "ARN du bucket S3 pour les Iceberg tables"
  value       = module.s3_iceberg.bucket_arn
}

output "landing_bucket_name" {
  description = "Nom du bucket S3 pour la landing zone"
  value       = module.s3_landing.bucket_id
}

output "landing_bucket_arn" {
  description = "ARN du bucket S3 pour la landing zone"
  value       = module.s3_landing.bucket_arn
}

output "kms_key_arn" {
  description = "ARN de la clé KMS"
  value       = module.kms.key_arn
}

output "snowflake_iam_role_arn" {
  description = "ARN du rôle IAM que Snowflake assume. À utiliser dans STORAGE_AWS_ROLE_ARN."
  value       = module.snowflake_iam_role.role_arn
}

output "snowflake_external_id" {
  description = "External ID. À utiliser dans STORAGE_AWS_EXTERNAL_ID."
  value       = module.snowflake_iam_role.external_id
  sensitive   = true
}

# Output pratique : snippet SQL prêt à coller pour CREATE EXTERNAL VOLUME
output "create_external_volume_sql" {
  description = "Snippet SQL prêt à exécuter dans Snowflake pour créer l'external volume"
  value       = <<-EOT
    CREATE OR REPLACE EXTERNAL VOLUME MCS_ICEBERG_VOLUME
      STORAGE_LOCATIONS = (
        (
          NAME             = 'mcs-iceberg-${var.aws_region}'
          STORAGE_PROVIDER = 'S3'
          STORAGE_BASE_URL = 's3://${module.s3_iceberg.bucket_id}/'
          STORAGE_AWS_ROLE_ARN     = '${module.snowflake_iam_role.role_arn}'
          STORAGE_AWS_EXTERNAL_ID  = '<voir terraform.tfvars : snowflake_external_id>'
        )
      )
      ALLOW_WRITES = TRUE;

    -- Après création, récupère l'IAM user ARN :
    DESCRIBE EXTERNAL VOLUME MCS_ICEBERG_VOLUME;
    -- Cherche STORAGE_AWS_IAM_USER_ARN dans la sortie.
    -- Mets cette valeur dans terraform.tfvars (variable snowflake_iam_user_arn)
    -- puis relance terraform apply ici.
  EOT
}

# -----------------------------------------------------------------------------
# Outputs Phase 4
# -----------------------------------------------------------------------------

output "dbt_artifacts_bucket_name" {
  description = "Nom du bucket S3 pour les artifacts dbt (manifest.json prod)"
  value       = module.s3_dbt_artifacts.bucket_name
}

output "dbt_artifacts_bucket_arn" {
  description = "ARN du bucket dbt-artifacts"
  value       = module.s3_dbt_artifacts.bucket_arn
}

output "github_actions_role_arn" {
  description = "ARN du IAM role assumable par GitHub Actions via OIDC. À configurer dans les workflows."
  value       = module.github_actions_oidc.role_arn
}

output "github_actions_oidc_provider_arn" {
  description = "ARN du provider OIDC GitHub. Partagé entre tous les rôles GitHub Actions."
  value       = module.github_actions_oidc.oidc_provider_arn
}

# -----------------------------------------------------------------------------
# Phase 8 : CloudFront outputs
# -----------------------------------------------------------------------------
# URLs publiques + IDs distribution. Les workflows GitHub Actions consomment
# les IDs comme variables (DBT_DOCS_CLOUDFRONT_ID, ELEMENTARY_CLOUDFRONT_ID)
# pour invalider le cache après chaque update.
# -----------------------------------------------------------------------------

output "dbt_docs_url" {
  description = "URL publique du site dbt docs (CloudFront). La distribution pointe déjà vers le préfixe S3 docs/."
  value       = var.enable_static_hosting ? "https://${module.cloudfront_dbt_docs[0].domain_name}/" : null
}

output "elementary_report_url" {
  description = "URL publique du Elementary report (CloudFront). La distribution pointe déjà vers le préfixe S3 elementary/."
  value       = var.enable_static_hosting ? "https://${module.cloudfront_elementary[0].domain_name}/" : null
}

output "dbt_docs_cloudfront_id" {
  description = "ID CloudFront pour la distribution dbt docs (à mettre comme GitHub variable DBT_DOCS_CLOUDFRONT_ID)."
  value       = var.enable_static_hosting ? module.cloudfront_dbt_docs[0].distribution_id : null
}

output "elementary_cloudfront_id" {
  description = "ID CloudFront pour la distribution Elementary (à mettre comme GitHub variable ELEMENTARY_CLOUDFRONT_ID)."
  value       = var.enable_static_hosting ? module.cloudfront_elementary[0].distribution_id : null
}
