output "role_arn" {
  description = "ARN du IAM role assumable par GitHub Actions"
  value       = aws_iam_role.github_actions.arn
}

output "role_name" {
  description = "Nom du IAM role"
  value       = aws_iam_role.github_actions.name
}

output "oidc_provider_arn" {
  description = "ARN de l'OIDC provider GitHub"
  value       = aws_iam_openid_connect_provider.github.arn
}
