# =============================================================================
# Module : Snowflake account role + grants
# =============================================================================
# Crée un account role et gère :
# - Sa hiérarchie (granted_to_roles : ce role est grant à quels parents)
# - Ses grants (privileges sur databases/schemas/objects)
# - Ses utilisateurs (granted_to_users : quels users ont ce role)
#
# Pattern functional / access roles :
# - Functional roles = ce que le user FAIT (ex: MCS_DEV_ENGINEER)
# - Access roles = sur QUOI il agit (ex: MCS_DEV_RW)
# - On grant les access roles AUX functional roles
# - On grant les functional roles AUX users
#
# Source : https://docs.snowflake.com/en/user-guide/security-access-control-considerations
# =============================================================================

# -----------------------------------------------------------------------------
# Le rôle lui-même
# -----------------------------------------------------------------------------
resource "snowflake_account_role" "this" {
  name    = var.name
  comment = var.comment
}

# -----------------------------------------------------------------------------
# Hiérarchie : ce rôle est grant à quels parents
# -----------------------------------------------------------------------------
# Best practice : tout rôle custom doit être grant à SYSADMIN minimum
# (pour que SYSADMIN puisse manager les objets owned par ce rôle).
# -----------------------------------------------------------------------------
resource "snowflake_grant_account_role" "to_parent_roles" {
  for_each = toset(var.granted_to_roles)

  role_name        = snowflake_account_role.this.name
  parent_role_name = each.value
}

# -----------------------------------------------------------------------------
# Grant le rôle à des users
# -----------------------------------------------------------------------------
resource "snowflake_grant_account_role" "to_users" {
  for_each = toset(var.granted_to_users)

  role_name = snowflake_account_role.this.name
  user_name = each.value
}

# -----------------------------------------------------------------------------
# Grants de privileges au niveau ACCOUNT
# Ex: CREATE DATABASE, CREATE WAREHOUSE, etc.
# -----------------------------------------------------------------------------
resource "snowflake_grant_privileges_to_account_role" "account_privileges" {
  count = length(var.account_privileges) > 0 ? 1 : 0

  privileges        = var.account_privileges
  account_role_name = snowflake_account_role.this.name
  on_account        = true
}

# -----------------------------------------------------------------------------
# Grants de privileges sur des DATABASES
# Format : { "DATABASE_NAME" = ["USAGE", "MONITOR"] }
# -----------------------------------------------------------------------------
resource "snowflake_grant_privileges_to_account_role" "database_privileges" {
  for_each = var.database_privileges

  privileges        = each.value
  account_role_name = snowflake_account_role.this.name

  on_account_object {
    object_type = "DATABASE"
    object_name = each.key
  }
}

# -----------------------------------------------------------------------------
# Grants de privileges sur des WAREHOUSES
# -----------------------------------------------------------------------------
resource "snowflake_grant_privileges_to_account_role" "warehouse_privileges" {
  for_each = var.warehouse_privileges

  privileges        = each.value
  account_role_name = snowflake_account_role.this.name

  on_account_object {
    object_type = "WAREHOUSE"
    object_name = each.key
  }
}

# -----------------------------------------------------------------------------
# Grants au niveau SCHEMA
# Format : list of objects { database, schema, privileges, on_future, on_all }
# -----------------------------------------------------------------------------
resource "snowflake_grant_privileges_to_account_role" "schema_privileges" {
  for_each = {
    for idx, grant in var.schema_grants :
    "${grant.database_name}_${grant.schema_name}_${idx}" => grant
  }

  privileges        = each.value.privileges
  account_role_name = snowflake_account_role.this.name

  on_schema {
    schema_name = "${each.value.database_name}.${each.value.schema_name}"
  }
}

# -----------------------------------------------------------------------------
# Grants au niveau SCHEMA OBJECTS (tables, views, etc.)
# Supporte on_future et on_all pour gérer les objets créés par dbt.
# IMPORTANT: on_all et on_future sont mutuellement exclusifs dans le provider,
# donc on sépare en deux resources distinctes.
# -----------------------------------------------------------------------------

# Grants sur ALL existing objects
resource "snowflake_grant_privileges_to_account_role" "schema_objects_grants_all" {
  for_each = {
    for idx, grant in var.schema_objects_grants :
    "${grant.database_name}_${grant.schema_name}_${grant.object_type}_${idx}" => grant
    if grant.on_all
  }

  privileges        = each.value.privileges
  account_role_name = snowflake_account_role.this.name

  on_schema_object {
    all {
      object_type_plural = each.value.object_type
      in_schema          = "${each.value.database_name}.${each.value.schema_name}"
    }
  }
}

# Grants sur FUTURE objects
resource "snowflake_grant_privileges_to_account_role" "schema_objects_grants_future" {
  for_each = {
    for idx, grant in var.schema_objects_grants :
    "${grant.database_name}_${grant.schema_name}_${grant.object_type}_future_${idx}" => grant
    if grant.on_future
  }

  privileges        = each.value.privileges
  account_role_name = snowflake_account_role.this.name

  on_schema_object {
    future {
      object_type_plural = each.value.object_type
      in_schema          = "${each.value.database_name}.${each.value.schema_name}"
    }
  }
}
