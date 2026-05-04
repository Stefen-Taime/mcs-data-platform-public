-- =============================================================================
-- Bootstrap : Création du service user Terraform dans Snowflake
-- =============================================================================
-- À exécuter UNE SEULE FOIS, manuellement, via Snowsight ou snowsql,
-- en étant connecté avec un user qui a le rôle ACCOUNTADMIN.
--
-- Pré-requis :
--   1. Avoir exécuté ./scripts/generate-snowflake-keys.sh
--   2. Avoir le contenu de scripts/keys/terraform_svc_key.pub sous la main
--
-- Source officielle :
-- https://docs.snowflake.com/en/user-guide/tutorials/terraforming-snowflake
-- =============================================================================

USE ROLE ACCOUNTADMIN;

-- -----------------------------------------------------------------------------
-- Création du service user
-- -----------------------------------------------------------------------------
-- TYPE = SERVICE : pas de MFA requis (mandatory pour les human users depuis 2024).
-- Auth : RSA key-pair seulement (pas de password).
-- -----------------------------------------------------------------------------

CREATE USER IF NOT EXISTS MCS_TERRAFORM_SVC
    TYPE = SERVICE
    COMMENT = 'Service user pour les déploiements Terraform de mcs-data-platform'
    DEFAULT_WAREHOUSE = NULL  -- Sera créé par Terraform
    DEFAULT_ROLE = SYSADMIN
    RSA_PUBLIC_KEY = '
-- ⚠️ REMPLACE CI-DESSOUS par le contenu de scripts/keys/terraform_svc_key.pub
-- SANS les lignes -----BEGIN PUBLIC KEY----- et -----END PUBLIC KEY-----
-- Sur une seule ligne.
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAxxx...REPLACE_ME...xxx
';

-- -----------------------------------------------------------------------------
-- Grants nécessaires pour que Terraform puisse gérer l'infra
-- -----------------------------------------------------------------------------
-- SYSADMIN     : créer/modifier databases, schemas, warehouses
-- SECURITYADMIN : créer/modifier roles, grants
-- USERADMIN    : créer/modifier users
-- -----------------------------------------------------------------------------

GRANT ROLE SYSADMIN TO USER MCS_TERRAFORM_SVC;
GRANT ROLE SECURITYADMIN TO USER MCS_TERRAFORM_SVC;
GRANT ROLE USERADMIN TO USER MCS_TERRAFORM_SVC;

-- Permission de créer des external volumes (account-level object)
GRANT CREATE EXTERNAL VOLUME ON ACCOUNT TO ROLE SYSADMIN;

-- -----------------------------------------------------------------------------
-- Vérification
-- -----------------------------------------------------------------------------

DESC USER MCS_TERRAFORM_SVC;
SHOW GRANTS TO USER MCS_TERRAFORM_SVC;

-- -----------------------------------------------------------------------------
-- Récupération des infos pour ton terraform.tfvars
-- -----------------------------------------------------------------------------
-- Pour configurer le provider Snowflake dans 02-snowflake, t'as besoin :
-- - organization_name : visible dans l'URL Snowsight (https://<org>-<account>.snowflakecomputing.com)
-- - account_name      : pareil
-- - user              : MCS_TERRAFORM_SVC
-- - role              : SYSADMIN (ou SECURITYADMIN selon resources)
-- - private_key_path  : ~/.ssh/keys/terraform_svc_key.p8

SELECT
    CURRENT_ORGANIZATION_NAME() AS organization_name,
    CURRENT_ACCOUNT_NAME() AS account_name,
    CURRENT_REGION() AS region;
