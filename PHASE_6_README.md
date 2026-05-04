# Phase 6 — End-to-End Pipeline (le moment où tout s'assemble)

C'est la phase où la stack devient **un produit data complet** : ingestion automatisée, transformation orchestrée par Cosmos, observability native.

## Ce qui est livré

```
airflow/
├── Dockerfile                                    # ✅ Updated : dbt dans venv séparé
├── requirements.txt                              # Cosmos + providers
│
├── dags/
│   ├── ingest_open_source_data.py                # ✅ NEW : ingestion 4 domaines
│   ├── dbt_transform.py                          # ✅ NEW : Cosmos avec 2 TaskGroups
│   └── master_pipeline.py                        # ✅ NEW : pattern monolithique alternatif
│
└── include/
    ├── config/
    │   ├── sources.py                            # ✅ NEW : config 4 domaines
    │   └── cosmos_config.py                      # ✅ NEW : ProfileConfig + RenderConfig + ExecutionConfig partagés
    └── helpers/
        └── snowflake_helpers.py                  # ✅ NEW : auth RSA key-pair, COPY INTO

.github/workflows/
└── astro_deploy_*.yml                            # ✅ Updated : download manifest depuis S3
```

## Architecture du pipeline

```
                           ┌─────────────────────────────────┐
                           │  GitHub : open-source-data       │
                           │  user.json, company.json,        │
                           │  commerce.csv, stripe.csv        │
                           └────────────────┬────────────────┘
                                            │
                                            ▼
                    ┌─────────────────────────────────────────┐
                    │  DAG : ingest_open_source_data         │
                    │  Schedule : cron 6h AM EST daily        │
                    │                                         │
                    │  TaskGroup user:                        │
                    │    fetch_from_github                    │
                    │    upload_to_s3_landing                 │
                    │    copy_into_snowflake_raw  ──── emits ─┼──┐
                    │                                         │  │
                    │  TaskGroup company:    [parallèle]      │  │
                    │    ... ──── emits ─────────────────────┼──┤  Datasets
                    │                                         │  │
                    │  TaskGroup commerce:   [parallèle]      │  │
                    │    ... ──── emits ─────────────────────┼──┤
                    │                                         │  │
                    │  TaskGroup stripe:     [parallèle]      │  │
                    │    ... ──── emits ─────────────────────┼──┘
                    └─────────────────────────────────────────┘
                                            │
                            (ALL Datasets fresh = trigger)
                                            │
                                            ▼
                    ┌─────────────────────────────────────────┐
                    │  DAG : dbt_transform                   │
                    │  Schedule : data-aware (Datasets)      │
                    │                                         │
                    │  ┌─────────────────────────────────┐   │
                    │  │ TaskGroup snapshots             │   │
                    │  │   snap_users                    │   │
                    │  │   snap_companies                │   │
                    │  └────────────┬────────────────────┘   │
                    │               ▼                         │
                    │  ┌─────────────────────────────────┐   │
                    │  │ TaskGroup models                │   │
                    │  │   stg_user__users               │   │
                    │  │   stg_company__companies        │   │
                    │  │   stg_commerce__orders          │   │
                    │  │   stg_stripe__payments          │   │
                    │  │      ▼                          │   │
                    │  │   int_orders__with_payments     │   │
                    │  │   int_users__current_with_company│  │
                    │  │      ▼                          │   │
                    │  │   dim_users (test après)        │   │
                    │  │   dim_companies (test après)    │   │
                    │  │   fct_orders (test après)       │   │
                    │  │   fct_payments (test après)     │   │
                    │  └─────────────────────────────────┘   │
                    └─────────────────────────────────────────┘
                                            │
                                            ▼
                          ┌─────────────────────────────┐
                          │  Snowflake MRT layer        │
                          │  (consommé par BI / ML)     │
                          └─────────────────────────────┘
```

## Patterns utilisés (les highlights pour entrevue)

### 1. Data-aware scheduling (pattern moderne 2026)

Le DAG `dbt_transform` n'a PAS de schedule cron. Il réagit aux Datasets émis par les tasks `copy_into_snowflake_raw` :

```python
DATASETS = {
    source.name: Dataset(
        f"snowflake://MCS_DWH/RAW/{source.snowflake_table}",
        extra={"format": source.file_format, "domain": source.name},
    )
    for source in SOURCES
}

# Dans dbt_transform.py
schedule=list(DATASETS.values())  # Trigger quand TOUS les datasets sont fresh
```

**Pourquoi c'est mieux que cron** :
- Pas de race condition (transform attend que tout soit ingéré)
- Pas de polling / sensors (zero overhead)
- Lineage natif visible dans Airflow UI ("Datasets" tab)
- Si l'ingestion est en retard, transform attend automatiquement

### 2. dbt dans un venv séparé (Cosmos best practice)

Le `Dockerfile` installe dbt dans `/usr/local/airflow/dbt_venv/` (pas dans le venv Airflow principal). Cosmos utilise `ExecutionMode.LOCAL` + `dbt_executable_path` pour pointer vers ce venv.

```dockerfile
RUN python -m venv ${DBT_VENV_PATH} && \
    . ${DBT_VENV_PATH}/bin/activate && \
    pip install --no-cache-dir dbt-core==1.9.0 dbt-snowflake==1.9.0 && \
    deactivate
```

**Pourquoi** : dbt et Airflow ont des deps qui peuvent entrer en conflit (pendulum, sqlalchemy, click). Un venv séparé = isolation totale, dbt peut upgrader sans casser Airflow.

### 3. Manifest pré-généré (10x plus rapide)

```python
DBT_MANIFEST_PATH = DBT_PROJECT_PATH / "target" / "manifest.json"

def get_project_config():
    return ProjectConfig(
        dbt_project_path=DBT_PROJECT_PATH,
        manifest_path=DBT_MANIFEST_PATH,  # ← LoadMode.DBT_MANIFEST
    )
```

**Sans pre-parsing** : Cosmos parse le projet à chaque DAG load → peut prendre 10-60 secondes pour des gros projets, exécuté à chaque dagbag refresh.

**Avec manifest** : Cosmos lit juste le JSON → < 1 seconde.

Le manifest est généré + uploadé à S3 par `dbt_deploy_prod.yml` (Phase 4), puis téléchargé par `astro_deploy_*.yml` avant le deploy.

### 4. Snapshots AVANT models (ordre critique)

```python
snapshots = DbtTaskGroup(select=["resource_type:snapshot"])
models = DbtTaskGroup(exclude=["resource_type:snapshot", "resource_type:seed"])

snapshots >> models  # ← ordre explicite
```

**Si on les met dans le même DbtTaskGroup**, Cosmos peut les paralléliser → `dim_users` lit l'ANCIENNE version de `snap_users` (pas encore updaté).

### 5. RSA key-pair JWT (auth 2026 mandatory)

```python
profile_mapping=SnowflakeEncryptedPrivateKeyPemProfileMapping(
    conn_id="snowflake_default",
    ...
)
```

Pas de password dans la connection. La clé est injectée via `SNOWFLAKE_PRIVATE_KEY_B64` env var (depuis Terraform 03-astro), décodée à runtime par `snowflake_helpers.py`.

### 6. Tests AFTER_EACH model

Cosmos default behavior : après chaque modèle, run ses tests. Si test fail → marker la task en failure → bloque les downstream.

```python
render_config=RenderConfig(
    test_behavior=TestBehavior.AFTER_EACH,
)
```

**Avantage** : on catch les data quality issues ASAP. Si `dim_users` a des duplicates, on stop le DAG avant que `fct_orders` joint avec et propage la corruption.

## Setup pour test local

```bash
cd airflow

# 1. Récupère le manifest dbt en local (ou génère-le)
cd ../dbt
dbt deps --target dev
dbt parse --target dev  # → génère target/manifest.json
cd ../airflow

# 2. Sync vers include/dbt
mkdir -p include/dbt/target
rsync -a --exclude='dbt_packages/' --exclude='logs/' ../dbt/ include/dbt/
cp ../dbt/target/manifest.json include/dbt/target/

# 3. Configure les secrets en local (.env)
cat > .env <<EOF
SNOWFLAKE_ACCOUNT=ABCDEFG-XY12345
SNOWFLAKE_USER=MCS_AIRFLOW_SVC
SNOWFLAKE_PRIVATE_KEY_B64=$(base64 -i ../scripts/keys/airflow_svc_key.p8 | tr -d '\n')
DBT_TARGET=dev
EOF

# 4. Démarre Airflow en local
astro dev start

# 5. Trigger les DAGs
# → UI : http://localhost:8080
# → Activer ingest_open_source_data, trigger manuellement
# → dbt_transform va s'auto-trigger via Datasets
```

## Démos pour entrevue Belron

### Démo 1 : Pipeline end-to-end visualisé (3 min)

- Open Airflow UI → DAGs view
- Show les 3 DAGs : `ingest_open_source_data`, `dbt_transform`, `master_pipeline` (paused)
- Click sur `dbt_transform` → Graph view
- "Vous voyez 1 task par modèle dbt avec son test associé. Si un test fail, le downstream est bloqué automatiquement."
- Click sur n'importe quel modèle → Logs → show les compiled SQL et les outputs

### Démo 2 : Data-aware scheduling (2 min)

- Open `ingest_open_source_data` → Datasets tab
- Show les 4 Datasets émis par les `copy_into_snowflake_raw`
- Open `dbt_transform` → "Schedule: 4 datasets"
- "Le DAG transform attend que TOUTES les sources soient ingérées avec succès"
- "Pas de cron, pas de race condition, pas de sensors qui pollent"

### Démo 3 : Test fail = blocage automatique (3 min)

- Aller dans Snowflake, casser une donnée volontairement (ex: dupliquer un user_id dans RAW.USER)
- Trigger `dbt_transform` manuellement
- Show le DAG : `stg_user__users.test_user_id_unique` fail
- Show que `int_users__current_with_company`, `dim_users`, `fct_orders` ont été marqués comme `upstream_failed`
- "On a évité de propager une dimension corrompue vers les marts"

### Démo 4 : Cosmos = lineage complet (2 min)

- Open `dbt_transform` → Graph view
- Show le DAG : ~25-30 tasks Airflow auto-générées depuis le projet dbt
- "Pas une ligne de Python pour chaque modèle. Cosmos lit le `manifest.json` et génère le DAG."
- "Quand on ajoute un modèle dbt, on push, on deploy → la task apparaît automatiquement dans Airflow"

### Démo 5 : Patterns alternatifs (1 min)

- Open `master_pipeline` (paused)
- "Pour les équipes qui préfèrent un master DAG monolithique, voici le pattern alternatif"
- "Datasets-based ou monolithique : tradeoff entre couplage et isolation"

## Coûts attendus en compute

Avec 4 sources de taille modeste (~10MB chacune) :

| Step | Snowflake credits/run | Time/run |
|---|---|---|
| Ingestion (4 COPY INTO Iceberg) | ~0.05 | 2-3 min |
| Snapshots (2 SCD2) | ~0.02 | 1 min |
| Models build (~15 modèles) | ~0.10 | 5-8 min |
| Tests (~80 tests) | ~0.05 | 2-3 min |
| **Total par run quotidien** | **~0.22 credits** | **~12 min** |

À l'échelle Belron (100x plus de données) : ~22 credits/jour ≈ **~$60/mois** en Snowflake compute pour le pipeline complet, hors stockage.

## Limitations actuelles (à savoir)

1. **`MCS_S3_LANDING_STAGE` doit être créé dans Snowflake** : pas encore terraformé. À ajouter en Phase 7. En attendant, créer manuellement :

```sql
-- Comme MCS_DEV_ENGINEER
CREATE STAGE MCS_DEV_DWH.RAW.MCS_S3_LANDING_STAGE
    URL = 's3://mcs-poc-landing-zone-us-east-1/'
    STORAGE_INTEGRATION = MCS_S3_INTEGRATION  -- créé en Phase 1B
    DIRECTORY = (ENABLE = TRUE)
    COMMENT = 'Stage pour ingestion depuis S3 landing';
```

2. **Tables Iceberg RAW à créer manuellement aussi** :

```sql
CREATE OR REPLACE ICEBERG TABLE MCS_DEV_DWH.RAW.USER (
    user_id VARCHAR,
    raw VARIANT,
    dt_current_timestamp TIMESTAMP_NTZ
)
CATALOG = 'SNOWFLAKE'
EXTERNAL_VOLUME = 'MCS_ICEBERG_VOLUME'
BASE_LOCATION = 'user/';

-- Idem pour COMPANY (JSON), COMMERCE (CSV typed), STRIPE (CSV typed)
```

3. **Pas encore de Slack alerting** : Phase 8 ajoutera les callbacks `on_failure_callback` qui pingent Slack.

4. **Pas encore d'observability** : Phase 8 ajoutera Elementary + dbt source freshness automatique.

## Phase 7 — c'est quoi ensuite

**Phase 7 = Promotion automatisée dev → qa → prod**

Aujourd'hui : promotion manuelle (merge dev → main → tag v*.*.*).

Phase 7 ajoute :
1. **Auto-merge bot** : après que `astro_deploy_qa.yml` soit vert pendant 24h sans erreur, auto-create une PR `main → release/v1.x.x`
2. **Smoke tests post-deploy** : DAGs spéciaux qui validate que les marts contiennent des données fresh, balance OK, etc.
3. **Rollback automatique** : si les smoke tests échouent en PROD, auto-rollback vers le tag précédent
4. **Approval workflow** : Slack notification au CTO → react ✅ → deploy procède
5. **Drift detection** : compare le manifest dbt en QA vs PROD, alerte si désync

Phase 7 = environ 1-2 jours.

**On enchaîne ou on pause pour tester Phases 1-6 ?**
