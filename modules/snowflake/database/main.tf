# =============================================================================
# Module : Snowflake database
# =============================================================================
# Wrapper simple autour de snowflake_database avec les defaults enterprise.
# - Time travel à 1 jour pour les non-prod (économie)
# - Time travel à 30 jours pour la prod (compliance + récupération d'erreurs)
# - External volume + catalog optionnels (pour Iceberg)
# =============================================================================

resource "snowflake_database" "this" {
  name    = var.name
  comment = var.comment

  # Time travel : 1 jour par défaut (économique), 30 jours pour la prod
  data_retention_time_in_days     = var.data_retention_time_in_days
  max_data_extension_time_in_days = var.max_data_extension_time_in_days

  # Pour les Iceberg tables : default external volume + catalog au niveau db
  # Quand setté, n'importe quelle Iceberg table créée dans cette db utilise
  # ce volume sans avoir à le spécifier explicitement.
  external_volume = var.external_volume_name
  catalog         = var.catalog_name

  # Best practice : déclarer pas transient (sauf si on veut explicitement
  # une db sans fail-safe)
  is_transient = var.is_transient
}
