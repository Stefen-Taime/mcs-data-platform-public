output "name" {
  description = "Nom du rôle"
  value       = snowflake_account_role.this.name
}

output "fully_qualified_name" {
  description = "Nom complètement qualifié"
  value       = snowflake_account_role.this.fully_qualified_name
}
