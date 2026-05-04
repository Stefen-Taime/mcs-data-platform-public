# =============================================================================
# Databases : DEV, QA, PROD
# =============================================================================
# Note : on définit le external_volume_name au niveau de chaque database
# pour que toutes les Iceberg tables créées dedans utilisent ce volume par défaut.
# =============================================================================

module "database" {
  source = "../../modules/snowflake/database"

  for_each = toset(local.environments)

  name    = "MCS_${each.value}_DWH"
  comment = "Data warehouse pour l'environnement ${each.value} - mcs-data-platform"

  data_retention_time_in_days     = local.data_retention_days[each.value]
  max_data_extension_time_in_days = each.value == "PROD" ? 90 : 14

  # External volume Iceberg : référence au module external-volume
  external_volume_name = module.external_volume.name

  is_transient = false # On veut le fail-safe partout en POC, sera optimisé en prod
}

# =============================================================================
# Schemas : LND, RAW, STG, INT, MRT pour chaque database
# =============================================================================
# Les noms de schemas sont identiques entre envs (ADR 002) pour permettre
# la portabilité du code dbt.
# =============================================================================

module "schema" {
  source = "../../modules/snowflake/schema"

  for_each = {
    for combo in flatten([
      for env in local.environments : [
        for layer in local.schema_layers : {
          key   = "${env}_${layer}"
          env   = env
          layer = layer
        }
      ]
    ]) : combo.key => combo
  }

  database_name = module.database[each.value.env].name
  name          = each.value.layer
  comment       = "Layer ${each.value.layer} pour ${each.value.env}"

  data_retention_time_in_days = local.data_retention_days[each.value.env]
}
