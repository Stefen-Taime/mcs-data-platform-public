# =============================================================================
# Warehouses : 8 au total (par env × workload)
# =============================================================================
# Driven par la matrix locals.warehouse_configs dans main.tf.
# Permet de scaler facilement : ajouter un workload = 1 ligne dans la matrix.
# =============================================================================

module "warehouse" {
  source = "../../modules/snowflake/warehouse"

  for_each = local.warehouse_configs

  name    = "MCS_${each.key}_WH"
  comment = "Warehouse pour ${each.value.workload} dans ${each.value.env}"

  warehouse_size      = each.value.size
  auto_suspend        = each.value.auto_suspend
  auto_resume         = true
  initially_suspended = true

  min_cluster_count = 1
  max_cluster_count = each.value.max_cluster_count
  scaling_policy    = each.value.workload == "BI" ? "STANDARD" : "ECONOMY"

  # Statement timeout 1h pour la plupart, 4h pour LOAD (gros COPY INTO)
  statement_timeout_in_seconds = each.value.workload == "LOAD" ? 14400 : 3600

  # Resource monitor par environnement
  resource_monitor_name = (
    each.value.env == "PROD" ? snowflake_resource_monitor.prod.name :
    each.value.env == "QA" ? snowflake_resource_monitor.qa.name :
    snowflake_resource_monitor.dev.name
  )
}

# =============================================================================
# Resource Monitors : cost guardrails par env
# =============================================================================
# Snowflake suspend automatiquement les warehouses quand on atteint les seuils.
# Notification à 75%, 90%, 100%, suspend à 100%, suspend immédiat à 110%.
# =============================================================================

resource "snowflake_resource_monitor" "dev" {
  provider        = snowflake.accountadmin
  name            = "MCS_DEV_RM"
  credit_quota    = var.dev_credit_quota
  frequency       = "MONTHLY"
  start_timestamp = "IMMEDIATELY"

  notify_triggers           = [50, 75, 90]
  suspend_trigger           = 100
  suspend_immediate_trigger = 110

  notify_users = var.notify_users
}

resource "snowflake_resource_monitor" "qa" {
  provider        = snowflake.accountadmin
  name            = "MCS_QA_RM"
  credit_quota    = var.qa_credit_quota
  frequency       = "MONTHLY"
  start_timestamp = "IMMEDIATELY"

  notify_triggers           = [50, 75, 90]
  suspend_trigger           = 100
  suspend_immediate_trigger = 110

  notify_users = var.notify_users
}

resource "snowflake_resource_monitor" "prod" {
  provider        = snowflake.accountadmin
  name            = "MCS_PROD_RM"
  credit_quota    = var.prod_credit_quota
  frequency       = "MONTHLY"
  start_timestamp = "IMMEDIATELY"

  notify_triggers           = [50, 75, 90]
  suspend_trigger           = 100
  suspend_immediate_trigger = 110

  notify_users = var.notify_users
}
