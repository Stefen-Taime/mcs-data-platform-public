output "name" {
  description = "Nom du service user"
  value       = snowflake_service_user.this.name
}

output "fully_qualified_name" {
  description = "Nom complètement qualifié"
  value       = snowflake_service_user.this.fully_qualified_name
}
