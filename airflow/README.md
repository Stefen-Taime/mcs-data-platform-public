# mcs-data-platform-airflow

Project Astro pour la plateforme mcs-data-platform.

Orchestre l'ingestion (sources GitHub → S3 → Snowflake RAW) et la transformation (dbt) via Airflow managé par Astronomer.

## Architecture

```
                         ┌──────────────────────┐
                         │  Airflow (Astro)     │
                         │  scheduler + workers │
                         └──────────┬───────────┘
                                    │
                                    ↓
            ┌───────────────────────────────────────────┐
            │ DAG : ingest_open_source_data_to_snowflake │ Phase 6
            └───────────────────────────────────────────┘
                                    ↓
            ┌───────────────────────────────────────────┐
            │ DAG : dbt_transform (Cosmos TaskGroup)     │ Phase 6
            └───────────────────────────────────────────┘
                                    ↓
                       Snowflake MRT tables
                                    ↓
                       BI tools / ML / Reports
```

## Pré-requis

- **Astro CLI** : `brew install astro` (Mac) ou voir [docs](https://www.astronomer.io/docs/astro/cli/install-cli)
- **Docker Desktop** running (pour `astro dev start`)
- Phase 1B Snowflake appliquée (user `MCS_AIRFLOW_SVC` créé)
- Phase 5 Astro appliquée (deployments DEV/QA/PROD créés)

## Setup local

```bash
# 1. Installe la CLI Astro
brew install astro

# 2. Authentifie-toi à Astro
astro login
# → Browser ouvre, sign in avec ton account Astronomer
# → Sélectionne l'organization

# 3. Démarre Airflow en local
cd airflow
astro dev start
# → Spin up 4 containers : scheduler, webserver, worker, postgres
# → UI accessible : http://localhost:8080 (admin/admin)

# 4. Vérifie le DAG example
# Dans l'UI : example_health_check doit apparaître et être unpause-able

# 5. Stop l'environnement local
astro dev stop
```

## Setup connections en local

Le fichier `airflow_settings.yaml` charge automatiquement les connections au démarrage. Pour que ça marche en local, il faut :

```bash
# 1. Copy ta clé Snowflake dans include/keys/ (gitignored)
mkdir -p include/keys
cp ../scripts/keys/airflow_svc_key.p8 include/keys/

# 2. Set env vars dans .env (créé à la racine du projet airflow)
cat > .env <<EOF
SNOWFLAKE_ACCOUNT=ABCDEFG-XY12345
SNOWFLAKE_USER=MCS_AIRFLOW_SVC
SLACK_WEBHOOK_TOKEN=xoxb-not-yet-configured
EOF

# 3. Restart Airflow pour charger les vars
astro dev restart
```

## Deploy vers Astro (manuel)

```bash
# Login + select workspace
astro login
astro workspace switch <WORKSPACE_ID>  # mcs-data-platform

# Deploy vers DEV
astro deploy <DEV_DEPLOYMENT_ID>
```

**Important : ne pas utiliser `astro deploy --dags` pour ce projet.** Les DAGs
importent `include/*` et `astronomer-cosmos`, donc il faut pousser l'image
complète pour garder le code Airflow, les helpers et les dépendances alignés.

**En général, on n'utilise PAS le deploy manuel** — on push vers Git et la CI gère.

## Deploy via CI/CD (Phase 5)

3 workflows GitHub Actions auto-deploy à chaque merge :

| Branch | Workflow | Target |
|---|---|---|
| `dev` | `astro_deploy_dev.yml` | mcs-airflow-dev |
| `main` (après QA validé) | `astro_deploy_qa.yml` | mcs-airflow-qa |
| Tag `v*.*.*` | `astro_deploy_prod.yml` | mcs-airflow-prod |

Voir `.github/workflows/astro_deploy_*.yml`.

## Structure du projet

```
airflow/
├── README.md                      # Ce fichier
├── Dockerfile                     # Astro Runtime base image
├── requirements.txt               # Python deps (Cosmos, Snowflake provider...)
├── airflow_settings.yaml          # Connections + Variables locales
├── .dockerignore
├── .astro/
│   └── config.yaml                # Config CLI astro
├── dags/                          # Tous les DAGs
│   └── example_health_check.py    # Placeholder, sera supprimé en Phase 6
├── tests/
│   └── dags/
│       └── test_dag_validity.py   # CI tests : import errors, owner, retries...
├── include/                       # Files copy dans le container Airflow
│   ├── dbt/                       # Symlink vers ../dbt/ (Cosmos lit le manifest)
│   └── keys/                      # gitignored : clés Snowflake locales
└── plugins/                       # Plugins Airflow customs (vide pour POC)
```

## Tests locaux

```bash
# DAG validity check
astro dev pytest tests/

# Test interactif d'un DAG
astro dev run dags test example_health_check 2026-05-01

# Logs d'une task spécifique
astro dev logs --since 1h
```

## Astro CLI cheatsheet

```bash
astro dev start                # Démarre en local
astro dev stop                 # Arrête (préserve volumes)
astro dev kill                 # Arrête et supprime volumes
astro dev restart              # Restart sans recréer

astro dev ps                   # Status des containers
astro dev logs                 # Logs aggregés
astro dev bash                 # Shell dans le scheduler container
astro dev pytest               # Run les tests pytest

astro dev parse                # Parse les DAGs sans démarrer (rapide)

astro deploy                   # Deploy vers le deployment courant
astro deployment list          # Liste tous les deployments
astro deployment runtime upgrade --deployment-id <ID>  # Upgrade runtime
```

## Phase 6 — c'est quoi ensuite

En Phase 6 :
- Supprimer `example_health_check.py`
- Créer `ingest_open_source_data_to_snowflake.py` : fetch GitHub → S3 → Snowflake RAW
- Créer `dbt_transform.py` avec Cosmos : 1 task Airflow par modèle dbt, lineage complet
- Configurer le schedule daily à 6h AM EST
- Phase 8 : Slack alerting + Elementary observability
