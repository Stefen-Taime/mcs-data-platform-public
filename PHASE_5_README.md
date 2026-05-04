# Phase 5 — Astro Deployments + Airflow project

Setup complet pour Apache Airflow managé par Astronomer, avec 3 environnements (DEV/QA/PROD) et CI/CD complète.

## Ce qui est livré

```
infrastructure/03-astro/                          # Terraform
├── main.tf                                       # Workspace + 3 deployments + 3 API tokens
├── variables.tf
├── outputs.tf
├── terraform.tfvars.example
├── versions.tf
└── README.md                                     # Runbook Terraform Astro

airflow/                                          # Astro project
├── README.md                                     # Runbook développeur
├── Dockerfile                                    # Astro Runtime 13.x
├── requirements.txt                              # Cosmos + Snowflake + AWS providers
├── airflow_settings.yaml                         # Connections + variables locales
├── .dockerignore, .gitignore
├── .astro/config.yaml
├── dags/example_health_check.py                  # Placeholder, sera supprimé Phase 6
├── tests/dags/test_dag_validity.py               # CI tests (import errors, owner, retries...)
├── include/                                      # Mounted dans le container
└── plugins/

.github/workflows/                                # 3 nouveaux workflows
├── astro_deploy_dev.yml                          # Push dev → mcs-airflow-dev
├── astro_deploy_qa.yml                           # Push main → mcs-airflow-qa
└── astro_deploy_prod.yml                         # Tag v*.*.* → mcs-airflow-prod (avec approval)
```

## Setup étape par étape

### 1. Créer un compte Astronomer

```
1. Aller sur https://www.astronomer.io/
2. Sign up trial (14 jours gratuits, suffisant pour le POC)
3. Skip le quick-start onboarding, on va tout faire via Terraform
4. Récupérer l'Organization ID (visible dans l'URL : /orgs/<ID>/)
```

### 2. Créer un Organization API token

```
Astro UI → Organization Settings → API Tokens → Create
- Name : terraform-mcs-data-platform
- Type : Organization
- Role : Organization Owner
- Expiry : 1 year

⚠️ Le token est visible UNE SEULE FOIS. Sauvegarde-le immédiatement.
```

### 3. Apply Terraform 03-astro

```bash
# 1. Set le token en env var
export ASTRO_API_TOKEN="<your-org-api-token>"

cd infrastructure/03-astro

# 2. Configurer
cp terraform.tfvars.example terraform.tfvars
# Éditer :
# - astro_organization_id (depuis l'URL Astro UI)
# - snowflake_account
# - snowflake_private_key_b64 (encoder la clé en base64)

# Encoder la clé :
KEY_B64=$(base64 -i ../../scripts/keys/airflow_svc_key.p8 | tr -d '\n')
echo "snowflake_private_key_b64 = \"$KEY_B64\"" >> terraform.tfvars

# 3. Init + apply
terraform init
terraform plan -out=plan.out
terraform apply plan.out

# Durée : 3-5 min (creation de workspaces et deployments est rapide chez Astro)
```

### 4. Configurer les GitHub Secrets pour les CI deploys

```bash
# Récupère les valeurs depuis Terraform et les pousse dans GitHub Secrets
cd infrastructure/03-astro

# Workspace
gh secret set ASTRO_WORKSPACE_ID < <(terraform output -raw workspace_id)

# Deployment IDs
gh secret set ASTRO_DEPLOYMENT_ID_DEV  < <(terraform output -raw dev_deployment_id)
gh secret set ASTRO_DEPLOYMENT_ID_QA   < <(terraform output -raw qa_deployment_id)
gh secret set ASTRO_DEPLOYMENT_ID_PROD < <(terraform output -raw prod_deployment_id)

# API tokens (sensibles)
terraform output -raw dev_deployer_token  | gh secret set ASTRO_API_TOKEN_DEV
terraform output -raw qa_deployer_token   | gh secret set ASTRO_API_TOKEN_QA
terraform output -raw prod_deployer_token | gh secret set ASTRO_API_TOKEN_PROD
```

### 5. Valider en local

```bash
# Install la CLI
brew install astro  # ou voir docs Astronomer

# Login
astro login

# Démarre Airflow en local (Docker requis)
cd airflow
astro dev start

# UI accessible : http://localhost:8080
# Login : admin / admin

# example_health_check doit apparaître. Trigger-le manuellement.
# Si ça échoue sur la connection Snowflake → vérifier .env et include/keys/
```

### 6. Premier deploy via CI

```bash
# Push une modif sur la branch dev
git checkout dev
git pull
echo "# trigger first deploy" >> airflow/dags/example_health_check.py
git add .
git commit -m "feat: first astro deploy"
git push origin dev

# → astro_deploy_dev.yml run
# → DAG validity tests passent
# → Astro deploy --dags-only (rapide, ~1-2 min)
# → Vérifier sur https://cloud.astronomer.io que le DAG apparaît dans mcs-airflow-dev
```

## Stratégie de promotion

```
feature/X branch
    ↓ PR + Slim CI dbt (Phase 4)
    ↓ Merge
dev branch ──────────→ astro_deploy_dev.yml ──→ mcs-airflow-dev
    ↓ tests live, validation business
    ↓ PR vers main
main branch ─────────→ astro_deploy_qa.yml ───→ mcs-airflow-qa
    ↓ regression tests, perf tests
    ↓ git tag v1.2.3
tag v*.*.* ──────────→ astro_deploy_prod.yml ──→ mcs-airflow-prod
                       (avec Required Reviewer approval)
```

## Coûts attendus

Avec hibernation DEV (Lun-Ven 8h-18h) :

| Deployment | Compute hours/mois | Coût approx |
|---|---|---|
| DEV (hibernation 50%) | ~220h | $30-50 |
| QA (24/7, SMALL) | 720h | $80-120 |
| PROD (24/7, MEDIUM, HA) | 720h | $300-500 |
| **Total POC** | | **~$500/mois** |

Trial 14 jours = **gratuit**. Idéal pour montrer la valeur avant de signer un contrat.

## Comment ça scale pour Belron

Si Belron veut migrer ce stack sur leur infra :

1. **Standard → Dedicated cluster** : ajouter `astro_cluster` resource pointant vers leur AWS account, change `type = "DEDICATED"` sur les deployments
2. **Multi-region** : créer 2-3 deployments par environment (us-east, eu-west, asia-pacific)
3. **Workload Identity** : utiliser `desired_workload_identity` pour assume des rôles AWS différents par deployment (séparation des permissions)
4. **Networking privé** : Dedicated cluster + VPC peering vers les sources internes Belron
5. **Multi-team** : créer des sub-workspaces par team (claims, fleet, retail) avec RBAC

## Pourquoi Astronomer plutôt que self-hosted ?

| Aspect | Self-hosted (MWAA / Cloud Composer / OSS) | Astronomer |
|---|---|---|
| Setup time | 2-4 semaines | 30 minutes |
| Maintenance | Constante (security patches, upgrades) | Zero |
| Airflow upgrades | Risqué (potentiel downtime) | One-click, rollback gratuit |
| Observabilité | À build (Datadog + Prometheus + Grafana) | Inclus (UI native) |
| Coût opérationnel | 1 FTE part-time minimum | Zero |
| Support | Self-help | 24/7 SLA |

Pour un POC ou une équipe data <10, Astronomer est imbattable. À grande échelle (Belron grade), **on évalue MWAA vs Astronomer** sur le ratio coût licence / effort opérationnel.

## Phase 6 — what's next

En Phase 6, on remplace l'`example_health_check.py` par les vrais DAGs :

1. **`ingest_open_source_data_to_snowflake.py`** : fetch les fichiers JSON/CSV depuis le repo GitHub Stefen-Taime/open-source-data, upload vers S3 landing, COPY INTO vers Iceberg RAW
2. **`dbt_transform.py`** : 1 task Airflow par modèle dbt via Cosmos, avec lineage et observability
3. **DAG dependencies** : ingestion → transform → notify
4. **Schedule** : daily à 6h AM EST

C'est là que la stack va vraiment briller : tu auras un end-to-end pipeline de production-grade qui consomme de la donnée externe, ingère, transforme et distribue.
