output "role_arn" {
  description = "ARN du rôle IAM. À utiliser dans STORAGE_AWS_ROLE_ARN du CREATE EXTERNAL VOLUME Snowflake."
  value       = aws_iam_role.snowflake.arn
}

output "role_name" {
  description = "Nom du rôle IAM"
  value       = aws_iam_role.snowflake.name
}

output "external_id" {
  description = "External ID configuré sur le rôle. À utiliser dans STORAGE_AWS_EXTERNAL_ID du CREATE EXTERNAL VOLUME Snowflake."
  value       = var.external_id
}

output "policy_arn" {
  description = "ARN de la politique attachée au rôle"
  value       = aws_iam_policy.snowflake_s3_access.arn
}
