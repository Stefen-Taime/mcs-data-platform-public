# Phase 7 — Promotion automatisée + Smoke tests + Rollback

C'est la phase qui transforme le pipeline d'un POC fonctionnel en un système **production-grade** qui s'auto-protège.

## Ce qui est livré

```
airflow/
├── dags/
│   └── smoke_tests_post_deploy.py                # ✅ NEW : 4 smoke tests post dbt_transform
└── include/
    └── sql/smoke_tests/                          # ✅ NEW : 4 SQL files
        ├── 01_freshness_check.sql                 # marts < 24h old?
        ├── 02_row_count_drift.sql                 # ±50% du baseline 7d?
        ├── 03_financial_reconciliation.sql        # orders ↔ payments cohérents?
        └── 04_scd2_integrity.sql                  # 1 et 1 seule version current?

dbt/
└── macros/blue_green_deploy.sql                  # ✅ NEW : 4 macros blue-green

.github/workflows/
├── auto_pr_main_to_release.yml                   # ✅ NEW : auto-PR si QA stable 24h
├── rollback_prod.yml                             # ✅ NEW : rollback Astro + Snowflake
├── drift_detection.yml                           # ✅ NEW : QA vs PROD nightly
└── astro_deploy_prod.yml                         # ✅ UPDATED : Slack notif

scripts/
└── slack_notify.py                               # ✅ NEW : helper notifications
```

## Architecture du flow promotion

```
                       Phase 6 (déjà en place)
                              │
                              ▼
      ┌─────────────────────────────────────────┐
      │  ingest → dbt_transform → marts updated  │
      └────────────────────┬────────────────────┘
                           │
                           ▼ (Datasets émis)
      ┌─────────────────────────────────────────┐
      │  smoke_tests_post_deploy DAG            │
      │  ├── freshness_check                     │
      │  ├── row_count_drift                     │
      │  ├── financial_reconciliation            │
      │  └── scd2_integrity                      │
      └─────────────┬───────────────┬───────────┘
                    │               │
              0 fails         2+ critical fails
                    │               │
                    ▼               ▼
      ┌──────────────────┐  ┌──────────────────────┐
      │  Slack ✅         │  │  rollback_prod.yml   │
      │  Continue         │  │  triggered (auto)    │
      │  business as usual│  │                      │
      └──────────────────┘  │  ├── identify target │
                            │  ├── astro deploy ←  │
                            │  ├── blue-green swap │
                            │  └── Slack 🚨        │
                            └──────────────────────┘


      Background workflows (cron)
      ───────────────────────────────────────────────

      4h AM EST daily      → auto_pr_main_to_release.yml
      ├── QA stable 24h?
      └── Yes → create PR : main → release/v1.x.x

      5h AM EST daily      → drift_detection.yml
      ├── Compare QA vs PROD manifests
      └── Drift > threshold → Slack alert
```

## Highlights Phase 7 (les patterns qui claquent)

### 1. Smoke tests post-deploy (pattern Vouch / Harness 2026)

**Build-breaking vs non-build-breaking** : seuls 3 des 4 smoke tests sont marqués `critical: True`. Le `row_count_drift` est en warning seulement (un drop peut être légitime un weekend).

**Confidence threshold** :
- 0 fails → ✅ tout va bien
- 1 fail (any) → ⚠️ Slack alert mais on continue
- 2+ critical fails → 🚨 auto-rollback

**Smoke tests sont focused, < 5 min total** :
- Pas de regression suite (ça c'est dbt tests pendant le build)
- Juste les checks qui valident la sanity macro du système

### 2. Blue-green deploy avec Snowflake zero-copy clone

```sql
-- Étape 1 : clone PROD vers BLUE (gratuit, instantané)
CREATE DATABASE MCS_PROD_DWH_BLUE CLONE MCS_PROD_DWH;

-- Étape 2 : dbt build dans BLUE (BI tools queryent toujours PROD)
dbt build --target prod_blue

-- Étape 3 : smoke tests sur BLUE
-- Si OK :
ALTER DATABASE MCS_PROD_DWH SWAP WITH MCS_PROD_DWH_BLUE;  -- atomique, < 1s

-- Si KO :
DROP DATABASE MCS_PROD_DWH_BLUE;  -- PROD intact, no harm done
```

**Avantages :**
- **Zero downtime** : BI tools voient PROD en permanence
- **Rollback gratuit** : juste un autre `SWAP`
- **Zero coût compute** : Snowflake clone = pointeurs vers les mêmes micro-partitions

### 3. Auto-PR bot avec stability gating

Le pattern moderne 2026 : **on ne promote pas juste sur "CI green à un instant T"**, on promote sur **"QA stable observée pendant 24h"**.

```yaml
# Logique simplifiée
SINCE=$(date -u -d "24 hours ago")
gh run list --workflow=dbt_deploy_qa.yml --created=">$SINCE" --jq '[.[].conclusion] | unique'
# Si tous "success" → create release PR
```

Évite les promotions précipitées après un fix de dernière minute qui n'a pas eu le temps de prouver sa stabilité.

### 4. Auto-bump semver basé sur conventional commits

```yaml
# feat: → minor bump (v1.2.3 → v1.3.0)
# BREAKING CHANGE: → major bump (v1.2.3 → v2.0.0)
# fix: ou autre → patch bump (v1.2.3 → v1.2.4)
```

Plus besoin de réfléchir : commit selon la convention, le bot calcule la version.

### 5. Rollback workflow : 2 actions parallèles

```
rollback_prod.yml :
  ├── identify-rollback-target   (récupère le tag précédent)
  ├── rollback-airflow           (Astro deploy le tag précédent)
  ├── rollback-snowflake         (blue-green swap back)
  └── notify                     (Slack + summary)
```

**RTO target : < 5 minutes** — c'est le standard 2026 pour des systèmes data critiques.

### 6. Drift detection nightly (early warning)

Compare les `manifest.json` de QA et PROD :
- Models présents en QA mais pas PROD = en attente de promotion
- Models présents en PROD mais pas QA = deprecation oubliée (red flag)
- Configs différentes (materialization, schema, tags) = drift

Si drift > seuil pendant 7 jours → alert. Évite que les envs divergent silencieusement.

### 7. Slack approval workflow

GitHub Environments + Slack notifications :
- Push tag `v1.2.3` → workflow triggered
- Slack notif au CTO avec lien direct vers GitHub Environments → Required reviewers
- CTO clique "Approve" → deploy procède
- Notification de succès/échec à la fin

## Setup étape par étape

### 1. Configurer Slack (optionnel mais recommandé)

```
1. Créer un Slack App : https://api.slack.com/apps → Create New App
2. Activer "Incoming Webhooks"
3. Ajouter à un channel (ex: #data-platform-deploys)
4. Copy le webhook URL
5. GitHub Secret : gh secret set SLACK_WEBHOOK_URL --body "https://hooks.slack.com/..."
```

### 2. (Optionnel) Personal Access Token pour auto-rollback

Pour que le DAG smoke_tests_post_deploy puisse trigger le workflow rollback_prod.yml, il faut un PAT avec scope `workflow` :

```bash
# 1. Créer un PAT : https://github.com/settings/tokens
#    Scope : workflow (uniquement)
# 2. Ajouter à Astro deployment env vars (Phase 5 Terraform 03-astro/main.tf)

# Dans 03-astro/main.tf, ajouter aux env vars :
{
    key       = "GITHUB_PAT"
    value     = var.github_pat_for_rollback
    is_secret = true
}
```

Sinon, l'auto-rollback ne marchera pas et il faudra trigger `rollback_prod.yml` manuellement depuis GitHub UI.

### 3. Tester le flow end-to-end

```bash
# 1. Valider que les smoke tests passent en local
cd airflow
astro dev start
# Trigger smoke_tests_post_deploy manuellement → tous PASS

# 2. Tester un blue-green deploy en local
cd dbt
dbt run-operation blue_green_create_target --target prod \
    --args '{prod_db: MCS_DEV_DWH, blue_db: MCS_DEV_DWH_BLUE}'
# Vérifier dans Snowsight que MCS_DEV_DWH_BLUE existe

# 3. Tester le rollback workflow (dry-run)
gh workflow run rollback_prod.yml \
    -f reason="test rollback" \
    -f target_tag="v1.0.0" \
    -f auto_triggered="false"
```

### 4. Activer les workflows en cron

Les workflows `auto_pr_main_to_release.yml` et `drift_detection.yml` sont sur cron — ils s'activent automatiquement à leur prochain trigger time.

Pour les forcer immédiatement :
```bash
gh workflow run auto_pr_main_to_release.yml
gh workflow run drift_detection.yml
```

## Démos pour entrevue Belron

### Démo 1 : Smoke tests qui catch un drift (3 min)

- Open Airflow UI → DAG `smoke_tests_post_deploy`
- Show le Graph view : 4 tasks parallèles + 1 evaluation finale
- Aller dans Snowflake, dupliquer une row dans `dim_users` (casse le SCD2)
- Re-trigger le DAG
- Show `04_scd2_integrity` → FAIL → `evaluate_results` → triggers rollback workflow
- "Le système s'auto-protège : 2+ critical fails = rollback automatique"

### Démo 2 : Blue-green deploy (3 min)

- Show le code dans `dbt/macros/blue_green_deploy.sql`
- "Snowflake zero-copy clone permet un deploy sans downtime"
- Math : "BI tools voient PROD en permanence, swap atomique < 1s, rollback gratuit"
- Show Snowsight : MCS_PROD_DWH + MCS_PROD_DWH_BLUE simultanément
- "Pendant le build, la production sert les requêtes business sans impact"

### Démo 3 : Auto-PR avec stability gating (2 min)

- Show le workflow `auto_pr_main_to_release.yml`
- "Pas de promotion juste sur CI green à un instant T. On exige 24h de stabilité observée."
- Show le code Python qui calcule la prochaine version semver depuis les commits
- "Conventional commits → auto-bump : feat → minor, fix → patch, BREAKING → major"

### Démo 4 : Rollback en < 5 min (3 min)

- Trigger manuel : `gh workflow run rollback_prod.yml -f reason="demo"`
- Show le workflow run :
  - `identify-rollback-target` : 5s
  - `rollback-airflow` : 2 min (Astro deploy du tag précédent)
  - `rollback-snowflake` : 30s (blue-green swap back)
  - `notify` : 2s
- "RTO < 5 minutes. Standard 2026 pour des systèmes data critiques."

### Démo 5 : Drift detection (2 min)

- Show artifact GitHub Actions : drift report JSON
- "Tous les jours à 5h AM, on compare QA vs PROD"
- "Si une promotion est oubliée pendant 7+ jours, le CTO reçoit un Slack"
- "Évite les divergences silencieuses entre les environments"

## Coûts attendus

| Composant | Coût mensuel |
|---|---|
| Smoke tests (4 tests × 365 runs/an) | ~0.5 Snowflake credits/mois (~$1) |
| Blue-green clone (zero-copy) | $0 (pointeurs métadata seulement) |
| Auto-PR bot (cron daily) | $0 (GitHub Actions free tier) |
| Drift detection (cron daily) | $0 |
| Rollback workflow (occasionnel) | $0 |
| Slack notifications | $0 |
| **Total Phase 7 incremental** | **~$1/mois** |

ROI massif : 1 incident PROD évité = potentiellement des $$$ en revenu BI sauvé.

## Limitations à connaître

1. **Le DAG `smoke_tests_post_deploy` a besoin du PAT GitHub pour auto-trigger le rollback** : sans PAT, fallback en alert-only. Phase 8 ajoutera une intégration PagerDuty pour les escalations.

2. **Le blue-green deploy macro n'est pas encore intégré dans astro_deploy_prod.yml** : pour l'instant le pattern "build dans BLUE → test → swap" est documenté mais pas automatisé. Étape suivante manuelle. Phase 8 / 9 l'intégrera fully.

3. **Drift detection ne check que `nodes` du manifest** : pas les `sources`, `tests`, `seeds`. Pour un check exhaustif, étendre le script Python.

4. **Pas encore d'agent IA pour failure classification** : pattern OpenClaw 2026 (cf. recherche) est intéressant mais overkill pour POC. À envisager si Belron grow l'équipe data au-delà de 5 personnes.

## Phase 8 — what's next

**Phase 8 = Observability + Alerting**

1. **Elementary** : data observability complète (test failures, anomaly detection, freshness)
2. **Slack alerting** : on_failure_callback sur tous les DAGs avec context (last log lines, lineage)
3. **Snowflake usage monitoring** : queries via INFORMATION_SCHEMA pour détecter les warehouses qui dépassent le budget
4. **dbt docs hosted** : sync `target/index.html` vers S3 + CloudFront pour intranet
5. **Lineage dashboard** : visualization end-to-end depuis sources jusqu'aux exposures
6. **PagerDuty integration** : escalation pour les incidents PROD critiques

Phase 8 = environ 1-2 jours.

**On enchaîne Phase 8 ou tu pause pour tester Phases 1-7 ?**
