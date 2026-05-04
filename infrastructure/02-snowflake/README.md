# 02-snowflake

Provisionne toute l'infrastructure Snowflake pour mcs-data-platform.

## Resources créées

| Resource | Count | Détails |
|---|---|---|
| Databases | 3 | `MCS_DEV_DWH`, `MCS_QA_DWH`, `MCS_PROD_DWH` |
| Schemas | 15 | `LND` / `RAW` / `STG` / `INT` / `MRT` × 3 envs |
| Warehouses | 8 | Par env × workload (DBT, BI, AIRFLOW, LOAD, CI) |
| External volume | 1 | `MCS_ICEBERG_VOLUME` (vers S3 Iceberg bucket) |
| Resource monitors | 3 | Un par env (cost guardrails) |
| Functional roles | 4 | Engineer, Reader, Transformer, Operator |
| Service users | 2 | `MCS_DBT_SVC`, `MCS_AIRFLOW_SVC` |
| Human users | 1 | Toi |

## Pré-requis

- ✅ `00-bootstrap` exécuté
- ✅ `01-aws` exécuté (premier apply, on a les ARNs S3 + IAM)
- ✅ `scripts/generate-snowflake-keys.sh` exécuté → 3 paires de clés RSA
- ✅ `scripts/01-snowflake-bootstrap-user.sql` exécuté manuellement
  - Crée `MCS_TERRAFORM_SVC` avec `terraform_svc_key.pub`
  - Lui donne SYSADMIN, SECURITYADMIN, USERADMIN
- ✅ Provider Terraform Snowflake : `snowflakedb/snowflake ~> 2.0`

## Workflow d'exécution

### Étape 1 — Préparation des variables

```bash
cp terraform.tfvars.example terraform.tfvars

# Remplis les valeurs :
# - snowflake_organization_name + snowflake_account_name (depuis Snowsight URL)
# - snowflake_external_id : MÊME valeur qu'en 01-aws (critique)
# - dbt_svc_rsa_public_key : contenu de scripts/keys/dbt_svc_key.pub
#   $ grep -v "^-----" scripts/keys/dbt_svc_key.pub | tr -d '\n'
# - airflow_svc_rsa_public_key : pareil avec airflow_svc_key.pub
# - human_user_email, human_user_initial_password
```

### Étape 2 — Premier apply

```bash
terraform init
terraform plan
terraform apply
```

Crée tout : databases, schemas, warehouses, roles, users, external volume.

⚠️ Le external volume est créé mais sa trust policy n'est pas encore valide
côté AWS — il faut faire le 2-step apply.

### Étape 3 — Récupérer l'IAM user ARN Snowflake

**Option A — Via Terraform output (recommandé)**

```bash
terraform output snowflake_iam_user_arn
```

Si l'output est `RUN_DESCRIBE_EXTERNAL_VOLUME_TO_RETRIEVE`, utilise l'option B.

**Option B — Via Snowflake directement**

Connecte-toi à Snowsight comme `MCS_TERRAFORM_SVC` (ou ACCOUNTADMIN) :

```sql
DESCRIBE EXTERNAL VOLUME MCS_ICEBERG_VOLUME;
```

Cherche dans la sortie le champ `STORAGE_AWS_IAM_USER_ARN`. Format :
```
arn:aws:iam::123456789012:user/abcd-s-c4e1234567
```

### Étape 4 — Mettre à jour 01-aws

```bash
cd ../01-aws
nano terraform.tfvars
# Décommente et remplis :
# snowflake_iam_user_arn = "arn:aws:iam::xxxxxx:user/abcd-s-xxxx"

terraform apply
```

La trust policy IAM se met à jour avec l'ARN réel. Snowflake peut maintenant
assumer le rôle pour accéder au bucket S3.

### Étape 5 — Validation finale

Reviens dans `02-snowflake/` et exécute :

```bash
terraform output verify_external_volume_command
```

Copie la commande SQL retournée et exécute-la dans Snowsight :

```sql
SELECT SYSTEM$VERIFY_EXTERNAL_VOLUME('MCS_ICEBERG_VOLUME');
```

Doit retourner `success: true` pour chaque vérification.

### Étape 6 — Test smoke

Crée une Iceberg table de test pour valider que tout fonctionne :

```sql
USE ROLE MCS_DEV_ENGINEER;
USE WAREHOUSE MCS_DEV_DBT_WH;

CREATE OR REPLACE ICEBERG TABLE MCS_DEV_DWH.RAW.smoke_test (
    id INT,
    label VARCHAR,
    created_at TIMESTAMP_NTZ
)
CATALOG = 'SNOWFLAKE'
EXTERNAL_VOLUME = 'MCS_ICEBERG_VOLUME'
BASE_LOCATION = 'smoke_test/';

INSERT INTO MCS_DEV_DWH.RAW.smoke_test VALUES
    (1, 'hello iceberg', CURRENT_TIMESTAMP());

SELECT * FROM MCS_DEV_DWH.RAW.smoke_test;

-- Vérifie sur S3 que les fichiers Parquet et metadata sont créés
-- aws s3 ls s3://mcs-poc-iceberg-data-us-east-1/ --recursive

-- Cleanup
DROP TABLE MCS_DEV_DWH.RAW.smoke_test;
```

Si tout passe : 🎉 **Phase 1B terminée**.

## Outputs utiles

```bash
# Map de toutes les databases
terraform output databases

# Map de tous les warehouses
terraform output warehouses

# Snippet prêt à coller dans dbt profiles.yml
terraform output dbt_connection_config
```

## Coût mensuel estimé (POC)

Avec les `credit_quota` du tfvars.example (50 + 30 + 200 = 280 credits/mois) :

| Edition | Coût credit | Coût mensuel max |
|---|---|---|
| Standard | $2 | ~$560 |
| Enterprise | $3 | ~$840 |
| Business Critical | $4 | ~$1,120 |

⚠️ Ce sont les **plafonds** définis par les resource monitors. Le coût réel
sera bien moindre (~$100-300/mois) en POC parce que les warehouses auto-suspend
agressivement et tu ne tournes pas tout 24/7.

## Pour détruire

```bash
# D'abord : drop manuellement toutes les Iceberg tables
USE ROLE ACCOUNTADMIN;
DROP TABLE IF EXISTS MCS_DEV_DWH.RAW.smoke_test;
-- etc. pour toutes les Iceberg tables existantes

# Ensuite :
terraform destroy
```

⚠️ Si tu détruis 02-snowflake **AVANT** 01-aws, les données Iceberg restent
sur S3 (orphelines mais accessibles). Tu peux les recréer avec un nouveau
external volume.

## Troubleshooting

### "External volume verification failed: Access Denied"

Tu as oublié l'étape 4 (mise à jour de la trust policy AWS). Re-checke :

```bash
cd ../01-aws
terraform output snowflake_iam_role_arn
# Vérifie que la trust policy IAM contient bien l'ARN du Snowflake user
aws iam get-role --role-name $(terraform output -raw snowflake_iam_role_arn | cut -d/ -f2)
```

### "Insufficient privileges to create external volume"

Le service user `MCS_TERRAFORM_SVC` n'a pas le grant `CREATE EXTERNAL VOLUME`.
Vérifie le SQL bootstrap (`scripts/01-snowflake-bootstrap-user.sql`) — il doit
inclure `GRANT CREATE EXTERNAL VOLUME ON ACCOUNT TO ROLE SYSADMIN;`.

### "Provider produced inconsistent final plan"

Bug connu de la v2 du provider sur certains nested blocks. Run :
```bash
terraform refresh
terraform apply
```
