output "name" {
  description = "Nom du warehouse"
  value       = snowflake_warehouse.this.name
}

output "fully_qualified_name" {
  description = "Nom complètement qualifié"
  value       = snowflake_warehouse.this.fully_qualified_name
}
