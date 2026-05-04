# 01-aws

Provisionne les ressources AWS pour mcs-data-platform.

## Resources créées

| Resource | Nom | Purpose |
|---|---|---|
| S3 bucket | `mcs-poc-iceberg-data-us-east-1` | Stockage des Iceberg tables (RAW layer) |
| S3 bucket | `mcs-poc-landing-zone-us-east-1` | Landing zone pour les fichiers source |
| KMS key | `alias/mcs-poc-data-key` | Encryption at rest des 2 buckets |
| IAM role | `mcs-poc-snowflake-iceberg-role` | Assumé par Snowflake pour accéder à S3 |
| IAM policy | `mcs-poc-snowflake-iceberg-role-policy` | Permissions S3 + KMS pour le rôle ci-dessus |

## Pré-requis

- ✅ `00-bootstrap` exécuté
- ✅ AWS CLI configuré (`aws configure`)
- ✅ Profil AWS avec droits admin (ou minimum : S3/KMS/IAM full access)

## Workflow d'exécution (2-step apply)

### Étape 1 — Premier apply

```bash
# Génère un external ID aléatoire et sécurisé
openssl rand -hex 24

# Copie le template et remplis le external_id généré
cp terraform.tfvars.example terraform.tfvars
nano terraform.tfvars  # remplis snowflake_external_id

# Apply
terraform init
terraform plan
terraform apply
```

À ce stade, le rôle IAM existe avec une trust policy temporaire qui autorise
seulement l'account root à l'assumer.

### Étape 2 — Création de l'external volume Snowflake

Va dans `02-snowflake` et exécute son apply (qui crée l'external volume).

### Étape 3 — Récupération de l'IAM user ARN

Dans Snowflake :

```sql
DESCRIBE EXTERNAL VOLUME MCS_ICEBERG_VOLUME;
```

Cherche dans la sortie le champ `STORAGE_AWS_IAM_USER_ARN`. Format typique :

```
arn:aws:iam::123456789012:user/abcd-s-c4e1234567
```

### Étape 4 — Deuxième apply

Reviens dans `01-aws/` :

```bash
nano terraform.tfvars
# Décommente la ligne et colle l'ARN récupéré :
# snowflake_iam_user_arn = "arn:aws:iam::123456789012:user/abcd-s-c4e1234567"

terraform apply
```

La trust policy se met à jour avec l'ARN réel. Snowflake peut maintenant
assumer le rôle.

### Étape 5 — Validation

```sql
SELECT SYSTEM$VERIFY_EXTERNAL_VOLUME('MCS_ICEBERG_VOLUME');
```

Doit retourner `success: true`.

## Outputs utiles

```bash
# Voir l'ARN du rôle IAM (à fournir à Snowflake)
terraform output snowflake_iam_role_arn

# Voir le SQL prêt à exécuter pour CREATE EXTERNAL VOLUME
terraform output create_external_volume_sql

# Voir les noms des buckets
terraform output iceberg_bucket_name
terraform output landing_bucket_name
```

## Coût mensuel estimé (POC)

| Resource | Coût |
|---|---|
| S3 storage (10 GB) | ~$0.23 |
| S3 requests (100k) | ~$0.50 |
| KMS key | $1.00 (flat) |
| IAM role | gratuit |
| **Total** | **~$2/mois** |

## Pour détruire

```bash
terraform destroy
```

⚠️ Si `allow_bucket_destroy = false` (prod), il faut d'abord vider les buckets manuellement.
