# =============================================================================
# Module : Snowflake warehouse
# =============================================================================
# Crée un virtual warehouse avec auto-suspend agressif (cost optimization)
# et resource monitor optionnel (cost guardrail).
#
# Best practices appliquées :
# - auto_suspend = 60 (minimum pratique, évite les coûts d'idle)
# - auto_resume = true (UX : pas besoin de wake up manuellement)
# - initially_suspended = true (pas de coût à la création)
# - Multi-cluster supporté (pour BI high-concurrency)
# =============================================================================

resource "snowflake_warehouse" "this" {
  name           = var.name
  comment        = var.comment
  warehouse_size = var.warehouse_size
  warehouse_type = var.warehouse_type

  auto_suspend        = var.auto_suspend
  auto_resume         = var.auto_resume
  initially_suspended = var.initially_suspended

  # Multi-cluster pour BI high-concurrency
  min_cluster_count = var.min_cluster_count
  max_cluster_count = var.max_cluster_count
  scaling_policy    = var.scaling_policy

  # Statement timeouts (cost protection : kill les queries qui partent en vrille)
  statement_timeout_in_seconds        = var.statement_timeout_in_seconds
  statement_queued_timeout_in_seconds = var.statement_queued_timeout_in_seconds

  # Resource monitor au niveau warehouse (en plus de l'account-level)
  resource_monitor = var.resource_monitor_name

  # Query acceleration (Enterprise edition seulement)
  enable_query_acceleration           = var.enable_query_acceleration
  query_acceleration_max_scale_factor = var.enable_query_acceleration ? var.query_acceleration_max_scale_factor : null
}
