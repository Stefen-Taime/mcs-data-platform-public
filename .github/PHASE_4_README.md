# Phase 4 — CI/CD avec GitHub Actions

Setup CI/CD complet pour le projet dbt avec **Slim CI**, déploiements automatisés QA/PROD, et cleanup nightly.

## Workflows créés

| Workflow | Trigger | Action | Durée typique |
|---|---|---|---|
| `dbt_ci.yml` | PR ouverte sur `dev`/`main` | Slim CI build sur PR schema | 5-15 min |
| `dbt_deploy_qa.yml` | merge sur `dev` | Full build sur QA | 15-30 min |
| `dbt_deploy_prod.yml` | merge sur `main` | Full build sur PROD + sync manifest | 15-30 min |
| `dbt_cleanup_pr.yml` | PR fermée | Drop schema PR éphémère | 1-2 min |
| `dbt_cleanup_stale.yml` | cron nightly 3h AM | Drop schemas DBT_PR_* > 7j | 1-2 min |

## Architecture du flow

```
                                                    ┌──────────────────┐
                                                    │  S3 Bucket :     │
                                                    │  mcs-poc-dbt-    │
                                                    │  artifacts       │
                                                    └────────┬─────────┘
                                                             │
                                                             │ manifest.json
                                                             │
    PR feature/X ──┐                                         │
                   ↓                                         │
              dbt_ci.yml ──── reads ─────────────────────────┘
                   │
                   ↓ build sur DBT_PR_42__* (MCS_QA_DWH)
                   ↓ comment résultat sur PR
                   ↓
              ✅ approval + merge → dev
                                ↓
                          dbt_deploy_qa.yml
                                ↓ build complet sur MCS_QA_DWH
                                ↓ tests passent
                                ↓
                          ✅ merge dev → main
                                ↓
                          dbt_deploy_prod.yml
                                ↓ build complet sur MCS_PROD_DWH
                                ↓ upload nouveau manifest.json à S3 ───────┐
                                                                            │
                                                                            ↓
                                                          (devient input du prochain Slim CI)
```

## Secrets GitHub à configurer

Aller dans **Settings → Secrets and variables → Actions → New repository secret** :

| Secret | Valeur | D'où ça vient |
|---|---|---|
| `AWS_GITHUB_ACTIONS_ROLE_ARN` | `arn:aws:iam::ACCOUNT:role/mcs-data-platform-github-actions-poc` | `terraform output github_actions_role_arn` (Phase 1A) |
| `DBT_ARTIFACTS_BUCKET` | `mcs-poc-dbt-artifacts-us-east-1` | `terraform output dbt_artifacts_bucket_name` |
| `SNOWFLAKE_ACCOUNT` | `<org>-<account>` | URL Snowsight |
| `SNOWFLAKE_USER` | `MCS_DBT_SVC` | Phase 1B |
| `SNOWFLAKE_PRIVATE_KEY` | Contenu de `dbt_svc_key.p8` (PEM format) | `cat scripts/keys/dbt_svc_key.p8` |

**Comment configurer `SNOWFLAKE_PRIVATE_KEY` :**

```bash
# Le secret doit contenir le PEM complet, BEGIN/END inclus, avec les newlines
cat scripts/keys/dbt_svc_key.p8
# -----BEGIN PRIVATE KEY-----
# MIIEvAIBADAN...
# ...
# -----END PRIVATE KEY-----
```

Copy-paste tout ça (avec les BEGIN/END markers) dans le GitHub Secret.

## Setup étape par étape

### 1. Mettre à jour Phase 1A Terraform

```bash
cd infrastructure/01-aws

# Editer terraform.tfvars : ajouter github_org et github_repo si pas déjà
cat >> terraform.tfvars <<EOF

# Phase 4 : GitHub Actions OIDC
github_org  = "Stefen-Taime"
github_repo = "mcs-data-platform"
EOF

terraform plan -out=phase4.tfplan
# Should show :
#   + module.s3_dbt_artifacts (1 resource)
#   + module.github_actions_oidc (3 resources : OIDC provider + role + policy)

terraform apply phase4.tfplan

# Récupère l'ARN du role et le nom du bucket
terraform output github_actions_role_arn
terraform output dbt_artifacts_bucket_name
```

### 2. Configurer les GitHub Secrets

Avec les outputs Terraform en main, configure les 5 secrets listés ci-dessus.

### 3. Configurer les GitHub Environments (recommandé)

Settings → Environments → New environment :

- **`qa`** : pas de protection (auto-deploy après merge sur `dev`)
- **`production`** : ajouter Required Reviewers (1 personne minimum)

### 4. First deploy : seed le manifest de prod

Le tout premier deploy n'a pas de `manifest.json` à comparer. Le `dbt_ci.yml` détecte ça et fait un full build à la place — pas de blocage.

Première fois :
```bash
# Push sur main pour trigger le premier prod deploy
git push origin main
# → dbt_deploy_prod.yml run
# → upload manifest.json à S3 prod/

# À partir de la 2e PR, le Slim CI marche normalement.
```

### 5. Test : ouvre une PR pour valider

```bash
git checkout -b test/ci-validation
# Modifie un modèle simple, ex: ajoute un commentaire dans stg_user__users.sql
git commit -am "test: validate CI pipeline"
git push -u origin test/ci-validation
# Ouvre la PR sur GitHub vers `dev`
```

Tu devrais voir :
1. `dbt Slim CI` workflow trigger automatiquement
2. Build sur schema `DBT_PR_<NUMBER>__STG`
3. Comment automatique sur la PR avec le résultat
4. À la fermeture de la PR : `Cleanup PR Schema` workflow drop le schema

## Slim CI : comment ça marche concrètement

### Le manifest.json

C'est un snapshot complet de l'état de prod : modèles, dépendances, configs, hash des SQL compilés.

```json
{
  "nodes": {
    "model.mcs_data_platform.fct_orders": {
      "raw_code": "WITH orders_enriched AS ...",
      "checksum": {"name": "sha256", "checksum": "abc123..."},
      ...
    }
  }
}
```

### state:modified+

dbt compare le manifest local (parse depuis le code de la PR) vs le manifest prod. Pour chaque modèle, il compare :
- `raw_code` checksum
- `config` (materialization, tags, etc.)
- `columns` declared
- `dependencies`

Si ça diffère → le modèle est `modified`. Le `+` ajoute tous les descendants downstream.

### --defer + --favor-state

Pour les modèles **non modifiés** dans la PR, dbt utilise les references du **state** (= prod) plutôt que du PR schema. Ça veut dire :

```sql
-- Dans le PR schema, fct_orders dépend de dim_users
-- dim_users n'est PAS modifié → dbt utilise MCS_PROD_DWH.MRT.dim_users
-- fct_orders est modifié → dbt build dans DBT_PR_42__MRT.fct_orders

SELECT *
FROM MCS_PROD_DWH.MRT.dim_users  -- ← deferred to prod
LEFT JOIN MCS_QA_DWH.DBT_PR_42__MRT.fct_orders  -- ← built in PR schema
```

`--favor-state` force le deferral même si la table existe localement (utile en cleanup partial).

### Le clone d'incremental models

Quand un modèle incremental est modifié, son target table n'existe pas encore dans `DBT_PR_42__MRT`. Donc `is_incremental()` = false → full-refresh inutile.

Solution : `dbt clone` les incrementals depuis prod vers le PR schema **avant** le build. Snowflake zero-copy clone est instantané et gratuit.

```bash
dbt clone --select config.materialized:incremental --state ./prod-manifest --target ci
# → CREATE TABLE DBT_PR_42__MRT.fct_orders CLONE MCS_PROD_DWH.MRT.fct_orders;
# → CREATE TABLE DBT_PR_42__MRT.fct_payments CLONE MCS_PROD_DWH.MRT.fct_payments;

dbt build --select state:modified+ --defer --state ./prod-manifest --target ci
# → fct_orders existe maintenant → is_incremental() = true → MERGE seulement les changes
```

## Coûts attendus

Économies vs full build (sur des données réelles type Belron 100M+ rows) :

| Scénario | Without Slim CI | With Slim CI | Économie |
|---|---|---|---|
| Modif 1 staging model | 100% du DAG | ~5% du DAG | 95% |
| Modif 1 mart | 100% du DAG | ~30% du DAG | 70% |
| Modif macro shared | 100% du DAG | ~100% (toutes les refs) | 0% |
| Modif YAML seul (pas SQL) | 100% du DAG | ~0% (pas de modèle modifié) | ~100% |

Sur Belron : facilement **3-5x moins de Snowflake credits** consommés en CI.

## Troubleshooting

### "Could not find manifest.json"

Premier deploy ou bucket S3 vide. Le workflow détecte ça et fait un full build. Normal.

### "is_incremental() is False" dans le PR schema

Le `dbt clone` a échoué OU le modèle incremental n'existe pas encore en prod (premier ajout). C'est OK : full-refresh sur la PR uniquement, normal sur le 1er ajout.

### "Cannot assume role" en OIDC

Vérifier dans le trust policy du IAM role :
- Le `sub` claim matche le format `repo:Stefen-Taime/mcs-data-platform:pull_request` ou `repo:Stefen-Taime/mcs-data-platform:ref:refs/heads/main`
- Le `aud` claim est `sts.amazonaws.com`
- L'OIDC provider a le bon thumbprint (vérif tous les 6 mois max)

### "PR schema still exists after PR closed"

`dbt_cleanup_pr.yml` a échoué. Le `dbt_cleanup_stale.yml` nightly va le drop dans 7 jours max. Pour cleanup manuel :

```bash
# En local
DBT_USER=cleanup PR_NUMBER=42 dbt run-operation drop_pr_schemas \
    --target ci \
    --args '{database: MCS_QA_DWH, pr_number: "42"}'
```

## Évolutions futures (Phase 8+)

- **Datafold integration** : data-diff cross-env automatique sur PR
- **Elementary alerting** : push test failures dans Slack
- **dbt-docs publication** : sync vers S3 + CloudFront pour intranet
- **Cross-account CI** : si Belron veut un account dev séparé du prod
