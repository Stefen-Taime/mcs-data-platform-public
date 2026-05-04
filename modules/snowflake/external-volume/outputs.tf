output "name" {
  description = "Nom de l'external volume"
  value       = snowflake_external_volume.this.name
}

output "fully_qualified_name" {
  description = "Nom complètement qualifié"
  value       = snowflake_external_volume.this.fully_qualified_name
}

# CRITIQUE pour le 2-step apply :
# Cet output expose l'ARN de l'IAM user que Snowflake a créé automatiquement.
# C'est cette valeur qu'il faut mettre dans terraform.tfvars de 01-aws
# (variable snowflake_iam_user_arn) puis re-apply 01-aws.
#
# Note: describe_output structure varies by provider version.
# Retrieve via: DESCRIBE EXTERNAL VOLUME <name>; after first apply.
output "snowflake_iam_user_arn" {
  description = "ARN de l'IAM user créé par Snowflake. À utiliser dans la trust policy de 01-aws au 2e apply."
  value       = try(snowflake_external_volume.this.describe_output[0]["STORAGE_AWS_IAM_USER_ARN"], "RUN_DESCRIBE_EXTERNAL_VOLUME_MANUALLY")
}

# Output pratique : commande à exécuter pour valider le volume
output "verify_command" {
  description = "Commande SQL à exécuter pour valider l'external volume après le 2e apply de 01-aws"
  value       = "SELECT SYSTEM$VERIFY_EXTERNAL_VOLUME('${snowflake_external_volume.this.name}');"
}
