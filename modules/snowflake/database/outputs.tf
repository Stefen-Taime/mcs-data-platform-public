output "name" {
  description = "Nom de la database"
  value       = snowflake_database.this.name
}

output "fully_qualified_name" {
  description = "Nom complètement qualifié de la database"
  value       = snowflake_database.this.fully_qualified_name
}
