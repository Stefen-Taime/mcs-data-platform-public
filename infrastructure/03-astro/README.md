# Phase 5 — Astro Deployments (Terraform)

Provisionne les environnements Airflow managés par Astronomer.

## Ressources créées

- **1 Workspace** : `mcs-data-platform`
- **3 Deployments** (type STANDARD multi-tenant) :
  - `mcs-airflow-dev` : low-cost, hibernation programmable (8h-18h Lun-Ven)
  - `mcs-airflow-qa` : taille S, 24/7
  - `mcs-airflow-prod` : taille M, haute disponibilité activée
- **3 Deployment API tokens** : pour les CI deploys via GitHub Actions

## Pré-requis

1. **Compte Astronomer** : créer un trial sur https://www.astronomer.io/ (14 jours gratuits, suffisants pour le POC)
2. **Organization API token** :
   - Astro UI → Organization Settings → API Tokens → Create
   - Type : Organization
   - Role : Organization Owner
   - **Sauvegarder le token** (visible une seule fois)
3. **Organization ID** : visible dans l'URL Astro UI : `https://cloud.astronomer.io/orgs/<ORG_ID>/`

## Setup

```bash
# 1. Auth Terraform vers Astro
export ASTRO_API_TOKEN="<your-org-api-token>"

# 2. Configurer les vars
cp terraform.tfvars.example terraform.tfvars
# Éditer : organization_id, snowflake_account, snowflake_private_key_b64

# 3. Encoder la clé privée Snowflake en base64
# (déjà générée par Phase 1B/scripts/generate-snowflake-keys.sh)
KEY_B64=$(base64 -i ../../scripts/keys/airflow_svc_key.p8 | tr -d '\n')
# Coller la valeur dans terraform.tfvars sous snowflake_private_key_b64

# 4. Init + apply
terraform init
terraform plan -out=plan.out
terraform apply plan.out

# Durée : ~3-5 min (création des deployments est rapide chez Astro)
```

## Récupérer les outputs pour GitHub Secrets

```bash
# IDs des deployments
terraform output dev_deployment_id
terraform output qa_deployment_id
terraform output prod_deployment_id

# Tokens (sensibles)
terraform output -raw dev_deployer_token  | gh secret set ASTRO_API_TOKEN_DEV
terraform output -raw qa_deployer_token   | gh secret set ASTRO_API_TOKEN_QA
terraform output -raw prod_deployer_token | gh secret set ASTRO_API_TOKEN_PROD

# Workspace ID
terraform output -raw workspace_id | gh secret set ASTRO_WORKSPACE_ID
```

## Coûts estimés (POC trial puis abonnement)

| Deployment | Scheduler | HA | Hibernation | Coût mensuel approx |
|---|---|---|---|---|
| DEV | SMALL | non | oui (8h-18h) | $30-50/mois |
| QA | SMALL | non | non | $80-120/mois |
| PROD | MEDIUM | oui | non | $300-500/mois |
| **Total POC** | | | | **~$500/mois** |

Ces estimations dépendent du volume de tasks. Le pricing Astro est consommation-based (Astro Credits + ressources).

Pour le POC Belron : utiliser le **trial gratuit 14 jours** pour la démo, puis passer en plan Annual si on continue.

## Hibernation DEV (économie de 70% sur le coût DEV)

Le deployment DEV est configuré avec `is_development_mode = true` et un `scheduled_hibernation` :

```
Lun-Ven 8h00 → 18h00 (heure de Montréal) : ACTIVE
Lun-Ven 18h00 → Mar 8h00 : HIBERNATED
Sam-Dim : HIBERNATED toute la journée
```

Pendant l'hibernation : pas de scheduler, pas de webserver, pas de tasks. Les coûts compute tombent à zéro. Le state est préservé, redémarrage automatique au wake-up.

## Si Belron veut plus tard un cluster dédié

Convertir vers `type = "DEDICATED"` :

1. Ajouter un `astro_cluster` resource (single-tenant K8s sur AWS account Belron)
2. Modifier les `astro_deployment` pour pointer vers le cluster :
   ```hcl
   type       = "DEDICATED"
   cluster_id = astro_cluster.belron.id
   ```
3. Cas d'usage : networking privé vers les sources Belron, compliance, multi-region.

## Ordre d'apply (dépendances)

```
00-bootstrap    (S3 backend) ✅
   ↓
01-aws          (S3 + KMS + IAM + GitHub OIDC) ✅
   ↓
02-snowflake    (DBs + WHs + roles + service users) ✅
   ↓
03-astro        ← TU ES ICI
```

Phase 03-astro consomme `MCS_AIRFLOW_SVC` créé en Phase 02 et utilise sa clé privée RSA pour l'auth Snowflake depuis Airflow.

## Troubleshooting

### "401 Unauthorized" au terraform apply

L'`ASTRO_API_TOKEN` est expiré ou invalide. Refaire un nouveau token Org Owner.

### "Workspace already exists"

Quelqu'un a créé manuellement un workspace avec le même nom. Soit l'importer dans Terraform :

```bash
terraform import astro_workspace.main <workspace_id>
```

Soit le supprimer manuellement avant le `terraform apply`.

### "Cluster not found" sur DEDICATED type

Le cluster doit exister AVANT le deployment. Si on convertit STANDARD → DEDICATED, créer le cluster en premier avec `terraform apply -target=astro_cluster.belron`.

### Les env vars secret ne sont pas visibles dans Astro UI

Normal. Les `is_secret = true` env vars sont chiffrées par Astro et non displayables. Pour les modifier : update via Terraform et `terraform apply`.
