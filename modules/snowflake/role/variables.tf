variable "name" {
  description = "Nom du rôle (ex: MCS_DEV_ENGINEER)"
  type        = string
}

variable "comment" {
  description = "Commentaire descriptif"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Hiérarchie
# -----------------------------------------------------------------------------
variable "granted_to_roles" {
  description = "Liste de rôles parents qui peuvent assumer ce rôle. Best practice : inclure SYSADMIN."
  type        = list(string)
  default     = []
}

variable "granted_to_users" {
  description = "Liste de users qui ont ce rôle"
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Privileges au niveau ACCOUNT
# -----------------------------------------------------------------------------
variable "account_privileges" {
  description = "Privileges niveau account (ex: CREATE DATABASE, CREATE WAREHOUSE)"
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Privileges sur DATABASES
# -----------------------------------------------------------------------------
variable "database_privileges" {
  description = "Map de DATABASE_NAME → liste de privileges. Ex: { MCS_DEV_DWH = [\"USAGE\", \"MONITOR\"] }"
  type        = map(list(string))
  default     = {}
}

# -----------------------------------------------------------------------------
# Privileges sur WAREHOUSES
# -----------------------------------------------------------------------------
variable "warehouse_privileges" {
  description = "Map de WAREHOUSE_NAME → liste de privileges. Ex: { MCS_DEV_DBT_WH = [\"USAGE\"] }"
  type        = map(list(string))
  default     = {}
}

# -----------------------------------------------------------------------------
# Privileges au niveau SCHEMA
# -----------------------------------------------------------------------------
variable "schema_grants" {
  description = "Liste de grants au niveau schema"
  type = list(object({
    database_name = string
    schema_name   = string
    privileges    = list(string)
  }))
  default = []
}

# -----------------------------------------------------------------------------
# Privileges sur les objets DANS les schemas (tables, views, etc.)
# -----------------------------------------------------------------------------
variable "schema_objects_grants" {
  description = "Liste de grants sur des types d'objets dans des schemas (avec support on_future / on_all)"
  type = list(object({
    database_name = string
    schema_name   = string
    object_type   = string # TABLES, VIEWS, MATERIALIZED VIEWS, etc. (PLURAL pour on_future/on_all)
    privileges    = list(string)
    on_future     = optional(bool, false)
    on_all        = optional(bool, false)
  }))
  default = []
}
