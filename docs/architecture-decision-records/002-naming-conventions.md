# ADR 002 — Conventions de nommage

**Statut** : Accepté
**Date** : 2026-05-01

## Décision

### Snowflake

| Type d'objet | Pattern | Exemples |
|---|---|---|
| Database | `MCS_{ENV}_DWH` | `MCS_DEV_DWH`, `MCS_QA_DWH`, `MCS_PROD_DWH` |
| Schema | `{LAYER}` (sans préfixe env) | `LND`, `RAW`, `STG`, `INT`, `MRT` |
| Warehouse | `MCS_{ENV}_{WORKLOAD}_WH` | `MCS_DEV_DBT_WH`, `MCS_PROD_BI_WH` |
| Account role | `MCS_{SCOPE}_{PURPOSE}` | `MCS_DEV_ENGINEER`, `MCS_BI_READER` |
| Service user | `MCS_{TOOL}_SVC` | `MCS_DBT_SVC`, `MCS_AIRFLOW_SVC` |
| Human user | `S{LAST_NAME}_{FIRST_INITIAL}` | `STAIME_S` |
| External volume | `MCS_{PURPOSE}_VOLUME` | `MCS_ICEBERG_VOLUME` |
| Resource monitor | `MCS_{ENV}_RM` | `MCS_PROD_RM` |

### AWS

| Type d'objet | Pattern | Exemples |
|---|---|---|
| S3 bucket | `mcs-{env}-{purpose}-{region}` | `mcs-poc-iceberg-data-us-east-1` |
| KMS key alias | `mcs-{env}-{purpose}-key` | `mcs-poc-data-key` |
| IAM role | `mcs-{env}-{purpose}-role` | `mcs-poc-snowflake-iceberg-role` |
| IAM policy | `{role-name}-policy` | `mcs-poc-snowflake-iceberg-role-policy` |

### Règles d'or

1. **MAJUSCULES pour Snowflake, lowercase pour AWS** — convention standard de chaque écosystème.

2. **Préfixe `MCS_` ou `mcs-`** — identifie le projet, évite les collisions si on
   ajoute d'autres projets dans le même compte plus tard.

3. **Environnement dans les databases/warehouses/roles, PAS dans les schemas.**

   *Pourquoi ?* Si les schemas étaient `DEV_RAW`, `QA_RAW`, `PROD_RAW`, le code dbt
   devrait être différent par environnement. En gardant `RAW` partout, le même
   modèle dbt fonctionne dans tous les envs sans modification — c'est le target
   qui change la database, pas le schema.

   Confirmé par les sources officielles 2026 : `articles.analytics.today/best-practices`
   et la doc Snowflake.

4. **Pas de dots dans les noms S3 buckets** — incompatible avec Snowflake
   external volumes (Snowflake utilise virtual-host-style URLs avec HTTPS).

5. **Pas de tirets dans les identifiers Snowflake** — usage de underscores
   uniquement. Permet d'éviter les double-quotes partout.

6. **Layers de schémas** :
   - `LND` (Landing) — fichiers déposés tels quels, format brut
   - `RAW` (Raw) — Iceberg tables, structure typée mais non transformée
   - `STG` (Staging) — vues dbt, rename/cast/cleanup minimal
   - `INT` (Intermediate) — tables dbt, joins et aggregations intermédiaires
   - `MRT` (Mart) — tables dbt, prêtes pour la consommation BI

## Justification

- Permet la **portabilité du code dbt** entre environnements (clé pour CI/CD)
- Réduit la **charge cognitive** : pattern prévisible
- Compatible avec les **best practices Snowflake** documentées
- Compatible avec les **contraintes techniques** (S3 virtual-host, RBAC)
