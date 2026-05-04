output "name" {
  description = "Nom du schema"
  value       = snowflake_schema.this.name
}

output "fully_qualified_name" {
  description = "Nom complètement qualifié (database.schema)"
  value       = snowflake_schema.this.fully_qualified_name
}

output "database_name" {
  description = "Nom de la database parent"
  value       = snowflake_schema.this.database
}
