# mcs-data-platform

Plateforme de données enterprise-grade end-to-end : ingestion, stockage, transformation, orchestration, observabilité et CI/CD multi-environnements (DEV / QA / PROD).

![Architecture globale de la plateforme](img/architecture.png)

> Vue d'ensemble : ingestion GitHub raw → S3 landing → Snowflake (RAW/STG/INT/MRT/OPR) orchestré par Airflow/Cosmos sur Astronomer, transformations dbt, observabilité Elementary, CI/CD GitHub Actions multi-env (DEV/QA/PROD), IaC Terraform.

## Stack technique

| Couche               | Outil                                                            |
| -------------------- | ---------------------------------------------------------------- |
| Cloud storage        | **AWS S3** (landing zone + Iceberg)                              |
| Cloud security       | **AWS KMS**, IAM, OIDC, Secrets Manager                          |
| Data warehouse       | **Snowflake** (tables natives + Iceberg externes)                |
| Transformations      | **dbt-core 1.11** + **dbt-snowflake**                            |
| Data quality         | **dbt tests** + **Elementary** (observability)                   |
| Orchestration        | **Apache Airflow** via **Astronomer Cosmos**                     |
| Hébergement Airflow  | **Astronomer Cloud** (DEV / QA / PROD)                           |
| IaC                  | **Terraform** (modules réutilisables + compositions)             |
| CI/CD                | **GitHub Actions** (13 workflows)                                |
| Notifications        | **Slack** + **PagerDuty**                                        |
| Docs                 | **dbt docs** + **Elementary report** publiés sur S3 + CloudFront |

## Architecture

```text
GitHub raw URLs (open-source-data repo)
        │
        ▼  Airflow DAG (ingest_open_source_data) — daily
S3 landing zone (mcs-poc-landing-zone-us-east-1)
        │
        ▼  COPY INTO orchestré par Airflow + bootstrap dbt macro
Snowflake RAW layer
        │
        ▼  dbt staging (views) — STG schema
Snowflake STG layer
        │
        ▼  dbt intermediate (ephemeral) — INT schema
        ▼  dbt marts (tables) — MRT schema
        ▼  dbt operational (FinOps) — OPR schema
        │
        ▼  dbt snapshots (SCD Type 2) — SNAPSHOTS schema
        ▼  Elementary observability — ELEMENTARY schema
        │
        ▼  BI consumers (rôle MCS_BI_READER)
```

Blue/green deployment supporté via macro `blue_green_deploy.sql` pour les marts en PROD.

## Structure du repo

```text
mcs-data-platform/
├── infrastructure/                    # Compositions Terraform
│   ├── 00-bootstrap/                  # S3 backend + DynamoDB lock (run UNE fois)
│   ├── 01-aws/                        # S3, KMS, IAM Snowflake, OIDC GitHub, CloudFront
│   ├── 02-snowflake/                  # Databases, schemas, warehouses, roles, users, ext volume
│   └── 03-astro/                      # Workspace, deployments DEV/QA/PROD, env vars, API token
│
├── modules/                           # Modules Terraform réutilisables
│   ├── aws/
│   │   ├── s3-bucket/
│   │   ├── kms-key/
│   │   ├── iam-snowflake-role/
│   │   ├── github-oidc-role/          # OIDC pour GitHub Actions → AWS
│   │   └── cloudfront-static-site/    # Hébergement docs dbt + Elementary
│   └── snowflake/
│       ├── database/  schema/  warehouse/
│       ├── role/  service-user/
│       └── external-volume/           # Iceberg integration
│
├── dbt/                               # Projet dbt
│   ├── models/
│   │   ├── staging/                   # 4 sources : commerce, company, stripe, user
│   │   ├── intermediate/              # customers, orders (ephemeral)
│   │   ├── marts/
│   │   │   ├── core/                  # dim_companies, dim_users
│   │   │   └── finance/               # fct_orders, fct_payments,
│   │   │                              # mart_company_revenue_monthly,
│   │   │                              # mart_customer_orders_summary
│   │   └── operational/               # FinOps : warehouse_costs, query_costs, storage_growth
│   ├── snapshots/                     # SCD2 sur companies + users
│   ├── macros/                        # blue_green_deploy, drop_pr_schemas, generate_schema_name…
│   ├── tests/                         # Tests singuliers (orphan, reconciliation)
│   ├── profiles.yml.example           # Template pour le local dev
│   ├── profiles.ci.yml                # Profil rendu en CI à partir des secrets
│   └── packages.yml                   # dbt_utils, codegen, dbt_expectations, elementary
│
├── airflow/                           # Projet Astronomer (Astro Runtime)
│   ├── dags/
│   │   ├── ingest_open_source_data.py # Ingestion GitHub raw → S3 → Snowflake RAW
│   │   ├── dbt_transform.py           # Cosmos task group sur le manifest dbt
│   │   ├── master_pipeline.py         # Pipeline full : ingest + transform + tests
│   │   ├── smoke_tests_post_deploy.py # Tests post-déploiement Snowflake
│   │   └── snowflake_usage_monitoring.py
│   ├── include/
│   │   ├── config/                    # cosmos_config, datasets, sources
│   │   ├── helpers/                   # snowflake_helpers, slack_callback
│   │   ├── sql/smoke_tests/
│   │   └── dbt/                       # Copie du projet dbt + manifest pour Cosmos
│   ├── Dockerfile                     # Astro Runtime + dbt venv séparé
│   ├── requirements.txt               # cosmos 1.14.1, providers Amazon/Snowflake/Slack
│   └── packages.txt
│
├── .github/
│   ├── workflows/                     # 13 GitHub Actions
│   │   ├── dbt_ci.yml                 # Build + tests sur PR (slim CI)
│   │   ├── dbt_deploy_qa.yml
│   │   ├── dbt_deploy_prod.yml        # Blue/green prod
│   │   ├── dbt_cleanup_pr.yml         # Drop des schemas PR à la fermeture
│   │   ├── dbt_cleanup_stale.yml      # Cron : nettoie les schemas PR orphelins
│   │   ├── dbt_docs_publish.yml       # dbt docs → S3/CloudFront
│   │   ├── elementary_observability.yml
│   │   ├── astro_deploy_dev.yml
│   │   ├── astro_deploy_qa.yml
│   │   ├── astro_deploy_prod.yml
│   │   ├── drift_detection.yml        # terraform plan scheduled
│   │   ├── rollback_prod.yml          # rollback manuel via workflow_dispatch
│   │   └── auto_pr_main_to_release.yml
│   ├── CODEOWNERS
│   ├── dependabot.yml
│   └── pull_request_template.md
│
├── scripts/
│   ├── 01-snowflake-bootstrap-user.sql        # Création MCS_TERRAFORM_SVC
│   ├── generate-snowflake-keys.sh             # RSA key-pairs pour service users
│   ├── prepare_astro_cosmos.sh                # Sync dbt/ → airflow/include/dbt/
│   ├── prepare_ci_dbt_profile.sh              # Génère profiles.yml en CI
│   ├── download_dbt_manifest_from_s3.sh       # Manifest pour Cosmos en CI
│   ├── slack_notify.py
│   └── pagerduty_notify.py
│
├── docs/architecture-decision-records/
│   ├── 001-iceberg-vs-native.md
│   ├── 002-naming-conventions.md
│   └── 003-rbac-strategy.md
│
├── CHANGELOG.md
└── PHASE_{4,5,6,7,8}_README.md         # Notes de phase (CI/CD, Airflow, dbt, prod, observability)
```

## Environnements

| Env  | Snowflake DB              | Astro deployment   | Trigger                  |
| ---- | ------------------------- | ------------------ | ------------------------ |
| DEV  | `MCS_DEV_DWH`             | `mcs-airflow-dev`  | push sur `dev`           |
| QA   | `MCS_QA_DWH`              | `mcs-airflow-qa`   | push sur `main`          |
| PROD | `MCS_PROD_DWH`            | `mcs-airflow-prod` | tag `v*` ou release      |
| PR   | `MCS_QA_DWH.DBT_PR_<num>` | —                  | PR ouverte (cleanup auto)|

## Conventions de nommage

| Type                   | Pattern                   | Exemple                                                            |
| ---------------------- | ------------------------- | ------------------------------------------------------------------ |
| AWS S3 bucket          | `mcs-{purpose}-{region}`  | `mcs-poc-iceberg-data-us-east-1`                                   |
| Snowflake database     | `MCS_{ENV}_DWH`           | `MCS_DEV_DWH`, `MCS_PROD_DWH`                                      |
| Snowflake schema       | `{LAYER}`                 | `LND`, `RAW`, `STG`, `INT`, `MRT`, `OPR`, `SNAPSHOTS`, `ELEMENTARY`|
| Snowflake warehouse    | `MCS_{ENV}_{WORKLOAD}_WH` | `MCS_DEV_DBT_WH`, `MCS_PROD_BI_WH`                                 |
| Snowflake role         | `MCS_{SCOPE}_{PURPOSE}`   | `MCS_DEV_ENGINEER`, `MCS_BI_READER`                                |
| Snowflake service user | `MCS_{TOOL}_SVC`          | `MCS_DBT_SVC`, `MCS_AIRFLOW_SVC`, `MCS_TERRAFORM_SVC`              |

Voir `docs/architecture-decision-records/002-naming-conventions.md`.

## Bootstrap initial

### Étape 0 — Prérequis

- Terraform >= 1.5
- AWS CLI configuré (admin)
- Compte Snowflake en `AWS us-east-1`
- User Snowflake `ACCOUNTADMIN` (utilisé une seule fois)
- Astro CLI + compte Astronomer Cloud
- Docker (pour les builds Airflow)

### Étape 1 — Bootstrap Terraform backend

```bash
cd infrastructure/00-bootstrap
terraform init && terraform apply
```

### Étape 2 — Génération des clés RSA pour Snowflake

```bash
./scripts/generate-snowflake-keys.sh
```

### Étape 3 — Service user Terraform Snowflake

Connecte-toi en `ACCOUNTADMIN` et exécute `scripts/01-snowflake-bootstrap-user.sql`.

### Étape 4 — Provisioning AWS

```bash
cd infrastructure/01-aws
terraform init && terraform apply
```

Crée :
- 2 buckets S3 (Iceberg + landing zone)
- 1 clé KMS
- Rôle IAM Snowflake
- Rôle OIDC GitHub Actions
- Distribution CloudFront pour les docs

### Étape 5 — Provisioning Snowflake

```bash
cd infrastructure/02-snowflake
terraform init && terraform apply
```

Puis récupère le `STORAGE_AWS_IAM_USER_ARN` et met à jour la trust policy AWS, puis :

```sql
SELECT SYSTEM$VERIFY_EXTERNAL_VOLUME('MCS_ICEBERG_VOLUME');
```

### Étape 6 — Provisioning Astronomer

```bash
cd infrastructure/03-astro
terraform init && terraform apply
```

Crée le workspace + 3 deployments (DEV/QA/PROD) + les variables d'environnement Snowflake/AWS/Slack.

### Étape 7 — Configuration GitHub

Configure les secrets et variables (`gh secret set`, `gh variable set`) :

- `AWS_OIDC_ROLE_ARN`
- `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_DBT_PRIVATE_KEY`, `SNOWFLAKE_DBT_PRIVATE_KEY_PASSPHRASE`
- `ASTRO_API_TOKEN`, `ASTRO_DEPLOYMENT_ID_DEV/QA/PROD`
- `SLACK_WEBHOOK_URL` *(optionnel)*
- Variables : `DBT_DOCS_CLOUDFRONT_URL`, `ELEMENTARY_REPORT_CLOUDFRONT_URL`

## Parcours CI/CD : du commit développeur à la PROD

Voici le cheminement complet d'un nouveau modèle dbt (ou DAG Airflow), depuis l'IDE local jusqu'à son arrivée en production. Chaque étape liste le **trigger**, le **workflow GitHub Actions**, et l'**effet** dans Snowflake / Astronomer / S3.

### Vue synthétique

```text
[ Dev local ] → branche feature
        │
        ▼ open PR → dev
[ dbt_ci.yml — Slim CI ]   schema isolé MCS_QA_DWH.DBT_PR_<num>
        │
        ▼ review + merge → dev
[ dbt_deploy_qa.yml + astro_deploy_dev.yml ]
        │
        ▼ auto_pr_main_to_release → PR dev → main
[ dbt_deploy_qa.yml + astro_deploy_qa.yml ] (sur main)
        │
        ▼ tag vX.Y.Z (release)
[ dbt_deploy_prod.yml (blue/green) + astro_deploy_prod.yml ]
        │
        ▼ post-deploy
[ smoke_tests_post_deploy DAG + dbt_docs_publish + elementary_observability ]
```

### Étape 1 — Développement local

Le développeur travaille sur une branche feature (`feat/new-model`) :

```bash
# dbt
cd dbt
export DBT_PROFILES_DIR="$PWD" DBT_USER=DEV
dbt deps
dbt build --select +my_new_model --target dev    # build dans MCS_DEV_DWH
sqlfluff lint models/marts/finance/my_new_model.sql

# Airflow (si DAG ou include/ touché)
cd ../airflow
./../scripts/prepare_astro_cosmos.sh
astro dev parse           # validation des DAGs
astro dev start           # Airflow + Cosmos local sur :8080
```

Pre-commit hooks (`.pre-commit-config.yaml`) : `sqlfluff`, `dbt parse`, vérifs YAML.

### Étape 2 — Pull Request → branche `dev`

Push de la branche → ouverture PR vers `dev`. Trois workflows se déclenchent :

**`dbt_ci.yml` — Slim CI** (≈ 5–10 min) :

| Step                         | Détail                                                                              |
| ---------------------------- | ----------------------------------------------------------------------------------- |
| Auth AWS                     | OIDC (`AWS_GITHUB_ACTIONS_ROLE_ARN`) — pas de long-lived keys                       |
| Auth Snowflake               | RSA key-pair JWT (`SNOWFLAKE_PRIVATE_KEY` secret)                                   |
| Profile dbt                  | `scripts/prepare_ci_dbt_profile.sh` → rend `profiles.yml` depuis les secrets        |
| Download manifest prod       | `s3://.../prod/manifest.json` (état de référence pour `--defer`)                    |
| Clone incremental models     | Évite full-refresh des tables `is_incremental()` — seulement les rows modifiées     |
| **dbt build slim**           | `--select state:modified+ --defer --favor-state --fail-fast` dans `DBT_PR_<num>`    |
| dbt tests                    | Tests singuliers + génériques, `store_failures` actif                               |
| SQLFluff lint                | Sur les fichiers `.sql` modifiés uniquement                                         |
| PR comment                   | Bot GitHub poste un récap sur la PR (status, schema, manifest source)               |

**`drift_detection.yml`** : `terraform plan` sur les 4 compositions, échoue si drift sur l'infra.

**Branch protection** sur `dev` : Slim CI doit être vert + 1 reviewer (CODEOWNERS).

### Étape 3 — Merge sur `dev`

Push sur `dev` déclenche en parallèle :

**`dbt_deploy_qa.yml`** :
1. `dbt deps`
2. `bootstrap_raw_sources` (idempotent — utile au tout 1er deploy si Airflow n'a pas encore ingest)
3. `dbt build --select tag:staging` (les snapshots dépendent des STG via `ref()`)
4. `dbt snapshot` (SCD2 sur `companies` + `users`)
5. `dbt build --exclude tag:staging resource_type:snapshot` (intermediate, marts, operational)
6. `dbt source freshness` (non-bloquant)
7. Upload `manifest.json` + `run_results.json` → `s3://.../qa/`

**`astro_deploy_dev.yml`** :
1. Sync dbt/ → `airflow/include/dbt/` via `prepare_astro_cosmos.sh`
2. Download `manifest.json` (depuis dbt docs publiés ou prod)
3. `astro dev parse` (test DAG integrity)
4. `astro deploy <DEPLOYMENT_ID_DEV> --force --wait` *(image deploy complet — pas `--dags`)*

**`elementary_observability.yml`** : génère le report HTML, push sur S3 + invalide CloudFront.

### Étape 4 — Promotion vers `main`

`auto_pr_main_to_release.yml` ouvre automatiquement une PR `dev → main` quand `dev` avance. Cette PR re-déclenche `dbt_ci.yml` (Slim CI sur `main`).

Après merge sur `main` :

| Workflow                  | Action                                                          |
| ------------------------- | --------------------------------------------------------------- |
| `dbt_deploy_qa.yml`       | Re-run sur `main` (idempotent — confirme la promotion)          |
| `astro_deploy_qa.yml`     | Deploy image complet vers `mcs-airflow-qa`                      |
| `dbt_docs_publish.yml`    | dbt docs → S3 `prod/docs/` → CloudFront invalidation            |
| `smoke_tests_post_deploy` | DAG Airflow lancé sur QA pour valider count rows + freshness    |

Branch protection sur `main` : Required Reviewers (1+) + status checks Slim CI + drift.

### Étape 5 — Release PROD (tag `vX.Y.Z`)

Création de tag → release GitHub :

**`dbt_deploy_prod.yml`** *(environment `production` — Required Reviewers GitHub)* :
1. Mêmes étapes que QA mais `--target prod` (DB `MCS_PROD_DWH`)
2. **Blue/green** via macro `blue_green_deploy.sql` :
   - Build des marts dans schema `MRT_GREEN`
   - Tests OK → swap `MRT` ↔ `MRT_GREEN`
   - Si tests fail → rollback automatique (le swap n'a pas lieu)
3. `dbt source freshness`
4. `dbt docs generate`
5. **CRITIQUE** : upload `manifest.json` + `catalog.json` + `run_results.json` →
   - `s3://.../prod/manifest.json` (consommé par Slim CI sur les futures PRs)
   - `s3://.../prod/history/manifest_<TIMESTAMP>.json` (audit)
6. Sync site dbt docs → S3 → CloudFront

**`astro_deploy_prod.yml`** :
- Tag image Docker `deploy-<date>`
- `astro deploy <DEPLOYMENT_ID_PROD> --force --wait`
- Notification Slack

**Concurrency** : `cancel-in-progress: false` sur les jobs prod — un deploy en cours n'est jamais coupé.

### Étape 6 — Post-déploiement & monitoring

| DAG / Workflow              | Fréquence | Rôle                                                       |
| --------------------------- | --------- | ---------------------------------------------------------- |
| `ingest_open_source_data`   | daily     | Pull GitHub raw → S3 → Snowflake RAW (COPY INTO)           |
| `dbt_transform`             | daily     | Cosmos rejoue le manifest dbt (re-tests inclus)            |
| `master_pipeline`           | daily     | Pipeline full ingest+transform+tests avec datasets         |
| `smoke_tests_post_deploy`   | on deploy | Counts, freshness, RBAC checks via SQL templates           |
| `snowflake_usage_monitoring`| daily     | Alimente les marts `OPR.*` (FinOps)                        |
| `elementary_observability`  | hourly    | Anomaly tests + report HTML → CloudFront                   |
| `drift_detection`           | nightly   | `terraform plan` sur toutes les compositions               |
| `dbt_cleanup_stale`         | weekly    | Drop les schemas `DBT_PR_*` orphelins (PR fermées non purgées) |

### Étape 7 — Rollback PROD

Manuel via `workflow_dispatch` :

```bash
gh workflow run rollback_prod.yml \
  -f target_image=deploy-2026-05-01T10-00-00 \
  -f restore_marts=true
```

Effet :
1. `astro deploy <PROD> --image-tag <target_image>` — restaure l'image Airflow précédente
2. Si `restore_marts=true` : swap `MRT_BLUE` ↔ `MRT` (la macro garde la version N-1 en blue)
3. Notification Slack + page PagerDuty si l'incident est ouvert

### Cleanup automatique des schémas PR

| Trigger                | Workflow                | Effet                                                |
| ---------------------- | ----------------------- | ---------------------------------------------------- |
| PR fermée / mergée     | `dbt_cleanup_pr.yml`    | `drop_pr_schemas` drop `DBT_PR_<num>`                |
| Cron hebdomadaire      | `dbt_cleanup_stale.yml` | Drop tous les `DBT_PR_*` > 7 jours sans PR ouverte   |

### Récapitulatif des secrets / variables GitHub

| Secret                                  | Usage                                               |
| --------------------------------------- | --------------------------------------------------- |
| `AWS_GITHUB_ACTIONS_ROLE_ARN`           | OIDC → assume role pour S3 / CloudFront             |
| `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER`   | Connexion dbt service user                          |
| `SNOWFLAKE_PRIVATE_KEY`                 | Clé RSA privée du service user `MCS_DBT_SVC`        |
| `SNOWFLAKE_PRIVATE_KEY_PASSPHRASE`      | Passphrase de la clé (optionnel)                    |
| `DBT_ARTIFACTS_BUCKET`                  | Bucket S3 du manifest                               |
| `ASTRO_API_TOKEN`                       | Auth Astro CLI                                      |
| `ASTRO_DEPLOYMENT_ID_DEV/QA/PROD`       | Cibles Astronomer par environnement                 |
| `SLACK_WEBHOOK_URL` *(optionnel)*       | Notifications Slack                                 |
| `PAGERDUTY_ROUTING_KEY` *(optionnel)*   | Alerting PROD                                       |

Voir `PHASE_4_README.md` pour le détail bas niveau de chaque workflow.

## Sécurité

- Aucun mot de passe : auth RSA key-pair pour tous les service users Snowflake.
- Clés stockées dans `~/.snowflake-keys/` *(jamais committées, `.gitignore` strict)*.
- GitHub Actions → AWS via OIDC *(pas de long-lived AWS keys)*.
- S3 : block-all-public, KMS encryption, versioning.
- State Terraform : S3 chiffré + DynamoDB lock.
- RBAC Snowflake granulaire : engineer / dbt service / airflow service / BI reader.

Voir `docs/architecture-decision-records/003-rbac-strategy.md`.

## Observabilité

- **Elementary** : anomaly tests, freshness, schema changes → schema `ELEMENTARY`. Report HTML publié sur CloudFront.
- **dbt docs** : lineage + descriptions → CloudFront.
- **Operational marts** (`OPR`) : coûts par warehouse, top queries chères, croissance du storage.
- **Snowflake usage DAG** : monitoring quotidien `SNOWFLAKE.ACCOUNT_USAGE`.
- **Slack** : callbacks Airflow + notifications dbt CI.
- **PagerDuty** : alerting incidents prod.

### Elementary — Dashboard global

![Elementary Dashboard](img/elementary-dashboard.png)

Vue d'ensemble santé de la plateforme sur 30 jours : **173 tests** (159 passed, 14 warning), **46 tables** monitorées (32 healthy, 14 warning), freshness checks, schema changes, anomaly detection et historique de runs (61 modèles, 0 erreur). C'est l'écran de pilotage opérationnel quotidien.

### Elementary — Lineage transverse

![Elementary Lineage](img/elementary-lineage.png)

DAG complet de la plateforme : sources Snowflake (`COMMERCE`, `STRIPE`, `COMPANY`, `USER`, `WAREHOUSE_METERING_HISTORY`, `QUERY_HISTORY`, `DATABASE_STORAGE_USAGE_HISTORY`, `TABLE_STORAGE_METRICS`) → modèles staging → intermediate → snapshots → marts finance (`mart_company_revenue_monthly`, `mart_customer_orders_summary`) + opérationnels FinOps + exposures BI (Revenue & Sales Dashboard, Customer 360 View, Churn Prediction Feature Set, Weekly Finance Report PDF).

### Elementary — Tests dbt project_evaluator

![Elementary Tests Results](img/elementary-tests-results.png)

Résultats des tests `dbt_project_evaluator` (linter d'architecture dbt) : 29 tests dont 16 passed et 13 warnings — détection de modèles non documentés, fan-out excessif, sources directement jointes, joins multiples, conventions de nommage non respectées, etc. Outil de gouvernance du projet dbt.

### Elementary — Performance des modèles

![Elementary Model Performance](img/elementary-model-performance.png)

Suivi des temps d'exécution dbt avec **change rate** par rapport à la médiane historique. Permet de détecter les régressions de perf : par exemple `int_all_graph_resources` a doublé son temps d'exécution (+132%), `fct_direct_join_to_source` (+130%). Indispensable pour le tuning warehouse + le SLO de fraîcheur.

## Documentation dbt

### dbt docs — Overview

![dbt docs Overview](img/dbt-docs-overview.png)

Site dbt docs publié sur CloudFront (`DBT_DOCS_CLOUDFRONT_URL`). Vue projet `mcs_data_platform` avec arborescence des modèles (staging, intermediate, marts, operational), snapshots, sources, exposures et tests — descriptions générées depuis les YAML, avec recherche full-text et filtres par tag/owner/materialization.

### dbt project_evaluator — Lineage architectural

![dbt project_evaluator Lineage](img/dbt-project-evaluator-lineage.png)

Vue lineage du package `dbt_project_evaluator` : il analyse le graphe dbt du projet (`int_all_graph_resources` → fact tables `fct_*` → tests d'architecture). Permet d'identifier modèles orphelins, antipatterns (joins directs sources, marts qui dépendent de marts, etc.) — base de la qualité long-terme de la modélisation.

## Documentation

- `CHANGELOG.md` — historique versionné des phases.
- `PHASE_4_README.md` — CI/CD GitHub Actions.
- `PHASE_5_README.md` — Airflow / Astronomer.
- `PHASE_6_README.md` — dbt project & best practices.
- `PHASE_7_README.md` — déploiement prod blue/green.
- `PHASE_8_README.md` — observabilité & FinOps.
- `dbt/README.md` — guide dbt local.
- `airflow/README.md` — guide Astro local.
- `infrastructure/03-astro/README.md` — deployments Astronomer.
- `docs/architecture-decision-records/` — ADRs.

## Maintenu par

Stefen Taime — mcsÉdition
