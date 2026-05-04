# =============================================================================
# Module : Snowflake service user (RSA key-pair auth)
# =============================================================================
# Crée un user de type SERVICE (pas de MFA, auth par RSA key-pair seulement).
# C'est le pattern moderne 2026, mandatory pour tous les service users.
#
# Note importante : la resource snowflake_service_user (introduite en v1.0.0+)
# est dédiée aux service users. Différente de snowflake_user qui est pour les
# human users (qui ont MFA mandatory).
#
# Source : https://registry.terraform.io/providers/snowflakedb/snowflake/latest/docs/resources/service_user
# =============================================================================

resource "snowflake_service_user" "this" {
  name    = var.name
  comment = var.comment

  # RSA public key : copier la valeur depuis scripts/keys/<user>_key.pub
  # SANS les lignes -----BEGIN PUBLIC KEY----- et -----END PUBLIC KEY-----
  # SANS les newlines, sur une seule ligne.
  rsa_public_key   = var.rsa_public_key
  rsa_public_key_2 = var.rsa_public_key_2

  default_warehouse = var.default_warehouse
  default_role      = var.default_role
  default_namespace = var.default_namespace

  # Disable email pour les service users (pas de notifications utilisateur)
  email = var.email
}
