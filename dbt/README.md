# mcs-data-platform-dbt

Project dbt pour la plateforme mcs-data-platform.

Transforme les données ingérées (Iceberg tables dans `RAW`) en datasets analytiques
prêts pour la consommation BI (`MRT`).

## Architecture

```
RAW (Iceberg, S3)              ← ingestion par Airflow
  ↓ {{ source() }}
STG (vues Snowflake)           ← rename + cast + cleanup
  ↓ {{ ref() }}
INT (ephemeral)                ← business logic intermédiaire
  ↓ {{ ref() }}
MRT (tables Snowflake)         ← entités finales (dim + fct)
  ↓
BI tools (Sigma, Looker, Tableau...)
```

## Pré-requis

- Python 3.10+
- Phase 1A et 1B du repo Terraform appliquées (Snowflake provisionné)
- Clés RSA générées : `scripts/keys/dbt_svc_key.p8`
- User Snowflake `MCS_DBT_SVC` créé avec sa clé publique

## Setup initial

```bash
# 1. Crée un virtualenv et installe les dépendances
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# 2. Configure ton profile dbt
cp profiles.yml.example ~/.dbt/profiles.yml
# Édite avec ton account_name et organization_name Snowflake

# 3. Installe les packages dbt
make deps

# 4. Vérifie la connexion
make debug
# Doit retourner "All checks passed!"

# 5. Setup pre-commit hooks
pre-commit install

# 6. Test : compile le projet
make compile
```

## Workflow quotidien

```bash
# Active ton venv
source .venv/bin/activate

# Crée une feature branch
git checkout -b feature/JIRA-123-add-customer-mart

# Modifie un modèle, run en local sur DEV
make build  # build + test, target=dev par défaut

# Avant de push, formatte et lint
make fmt    # auto-fix SQLFluff
make lint   # check final

# Push, ouvre une PR vers dev
git push origin feature/JIRA-123-add-customer-mart
```

## Structure du projet

```
dbt/
├── README.md                       # Ce fichier
├── dbt_project.yml                 # Config principale
├── packages.yml                    # Dépendances dbt
├── profiles.yml.example            # Template de connexion
├── requirements.txt                # Dépendances Python
├── Makefile                        # Shortcuts commandes
├── .sqlfluff                       # Config linter SQL
├── .pre-commit-config.yaml         # Hooks pre-commit
│
├── macros/                         # Macros Jinja réutilisables
│   ├── generate_schema_name.sql    # Override custom schemas
│   ├── generate_database_name.sql  # Override custom databases
│   ├── grant_select_on_marts_to_bi_reader.sql   # Hook on-run-end
│   └── cents_to_dollars.sql        # Helper Stripe
│
├── models/
│   ├── staging/                    # Vues : rename + cast
│   │   ├── user/
│   │   │   ├── _user__sources.yml
│   │   │   ├── _user__models.yml
│   │   │   └── stg_user__users.sql
│   │   ├── company/
│   │   ├── commerce/
│   │   └── stripe/
│   │
│   ├── intermediate/               # Ephemeral : business logic intermédiaire
│   │   └── (à venir Phase 3)
│   │
│   └── marts/                      # Tables : entités business
│       ├── core/
│       │   ├── dim_users.sql       (Phase 3)
│       │   └── dim_companies.sql   (Phase 3)
│       └── finance/
│           ├── fct_orders.sql      (Phase 3)
│           └── fct_payments.sql    (Phase 3)
│
├── tests/                          # Tests data customs (singular tests)
├── seeds/                          # Lookup tables CSV (currency rates, etc.)
├── snapshots/                      # SCD Type 2 snapshots
├── analyses/                       # Queries ad-hoc, jamais matérialisées
└── docs/
    ├── style_guide.md
    └── data_dictionary.md
```

## Conventions de nommage

| Layer | Préfixe | Pattern | Exemple |
|---|---|---|---|
| Sources | n/a | `raw_<source>.<TABLE>` | `raw_user.USER` |
| Staging | `stg_` | `stg_<source>__<entity>.sql` | `stg_user__users.sql` |
| Intermediate | `int_` | `int_<entity>__<purpose>.sql` | `int_orders__with_payments.sql` |
| Marts (dim) | `dim_` | `dim_<entity>.sql` | `dim_users.sql` |
| Marts (fct) | `fct_` | `fct_<event>.sql` | `fct_orders.sql` |

**Important** : 2 underscores entre `source` et `entity` (`stg_user__users`, pas `stg_user_users`)
pour permettre le parsing du nom (source, entité, etc.).

## Schemas par environnement

Le pattern de schemas est géré par `macros/generate_schema_name.sql` :

| Target | Database | Schema final exemple |
|---|---|---|
| `dev` | `MCS_DEV_DWH` | `DBT_DEV_STAIME__STG` |
| `ci` | `MCS_QA_DWH` | `DBT_PR_42__STG` (par numéro de PR) |
| `qa` | `MCS_QA_DWH` | `STG` (sans préfixe) |
| `prod` | `MCS_PROD_DWH` | `STG` (sans préfixe) |

Cela permet :
- Plusieurs devs travaillent en parallèle sans collision (`STAIME` vs `JDOE`)
- Chaque PR a son sandbox isolé
- QA et PROD ont des schemas identiques (portabilité du code SQL)

## Tests obligatoires

- `unique` + `not_null` sur **toutes les PK** (severity = error)
- `relationships` sur **toutes les FK** (severity = warn minimum)
- `accepted_values` sur les colonnes catégorielles
- Au moins 1 test métier par mart (`dbt_expectations.expect_*`)

## Selectors utiles

```bash
# Build tout le projet
dbt build

# Build seulement les modèles modifiés + descendants (Slim CI)
dbt build --select state:modified+ --defer --state ./prod-manifest

# Build par tag
dbt build --select tag:staging
dbt build --select tag:finance

# Build par source (et tout ce qui descend)
dbt build --select source:raw_user+

# Build par layer
dbt build --select staging.user
dbt build --select marts.finance

# Tester juste un modèle + ses tests
dbt build --select stg_user__users
```

## Pour aller plus loin

- [Style guide complet](docs/style_guide.md)
- [Data dictionary](docs/data_dictionary.md)
- [dbt official best practices](https://docs.getdbt.com/best-practices)
- [Slim CI explained](https://docs.getdbt.com/best-practices/best-practice-workflows#run-only-modified-models-to-test-changes-slim-ci)
