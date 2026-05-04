# =============================================================================
# Module : Snowflake schema
# =============================================================================
# Wrapper simple autour de snowflake_schema.
# Note : on ne mets PAS de préfixe env dans les noms de schema (ex: LND, RAW...).
# Voir docs/architecture-decision-records/002-naming-conventions.md.
# =============================================================================

resource "snowflake_schema" "this" {
  database = var.database_name
  name     = var.name
  comment  = var.comment

  # Si la db parent a un external volume, le schema l'hérite par défaut.
  # Override seulement si on a besoin d'un volume différent pour ce schema.
  external_volume = var.external_volume_name

  data_retention_time_in_days     = var.data_retention_time_in_days
  max_data_extension_time_in_days = var.max_data_extension_time_in_days

  is_transient = var.is_transient
}
