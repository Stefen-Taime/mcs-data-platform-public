# Phase 8 — Observability + Alerting (la finale)

C'est la phase qui transforme le système en **plateforme observée** : data quality continue, alerting multi-canal, FinOps natif, lineage hosted.

## Ce qui est livré

```
dbt/
├── dbt_project.yml                              # ✅ UPDATED : elementary + operational schemas
├── models/
│   ├── marts/
│   │   └── _elementary_anomaly_tests.yml         # ✅ NEW : anomaly detection sur fct/dim
│   └── operational/                             # ✅ NEW : 3 models FinOps
│       ├── _operational__sources.yml             # SNOWFLAKE.ACCOUNT_USAGE
│       ├── opr_warehouse_costs_daily.sql         # incremental, $/jour/warehouse
│       ├── opr_query_costs_top.sql               # top 100 queries chères 30j
│       └── opr_storage_growth_trend.sql          # storage trend 90j

airflow/
├── dags/
│   ├── ingest_open_source_data.py                # ✅ UPDATED : on_failure_callback
│   ├── dbt_transform.py                          # ✅ UPDATED : on_failure_callback
│   ├── smoke_tests_post_deploy.py                # ✅ UPDATED : PagerDuty escalation
│   └── snowflake_usage_monitoring.py             # ✅ NEW : daily credits + budget alerts
└── include/helpers/
    └── slack_callback.py                         # ✅ NEW : rich context Slack callbacks

scripts/
├── slack_notify.py                              # (Phase 7)
└── pagerduty_notify.py                          # ✅ NEW : Events API v2 helper

modules/aws/
└── cloudfront-static-site/                      # ✅ NEW : module Terraform
    ├── main.tf                                  # OAC + distribution + cache config
    ├── variables.tf
    └── outputs.tf

infrastructure/01-aws/
├── main.tf                                      # ✅ UPDATED : 2 CloudFront distributions
├── variables.tf                                 # ✅ UPDATED : enable_static_hosting
└── outputs.tf                                   # ✅ UPDATED : URLs publiques + IDs

.github/workflows/
├── elementary_observability.yml                 # ✅ NEW : nightly edr report + Slack alerts
└── dbt_docs_publish.yml                         # ✅ NEW : sync docs vers S3 + CloudFront
```

## Architecture observability

```
                  PIPELINE PRODUCTION
                       │
                       ▼
   ┌────────────────────────────────────────────────────────┐
   │  ingest → dbt_transform → smoke_tests → marts          │
   │     │             │              │                     │
   │     │             │              │                     │
   │ on_failure   on_failure    on_failure                  │
   │   ↓             ↓              ↓                       │
   │ Slack         Slack       Slack + PagerDuty            │
   │ callback     callback    (si 2+ critical)              │
   └────────┬───────────────────────────────────────────────┘
            │
            ▼ (artifacts uploadés via on-run-end hook)
   ┌────────────────────────────────────────────────────────┐
   │  ELEMENTARY schema (Snowflake)                         │
   │  ├── dbt_run_results                                   │
   │  ├── dbt_invocations                                   │
   │  ├── dbt_models                                        │
   │  ├── dbt_tests                                         │
   │  ├── elementary_test_results (anomaly tests)           │
   │  └── monitors_runs                                     │
   └────────┬───────────────────────────────────────────────┘
            │
            ▼ (cron 7h AM)
   ┌────────────────────────────────────────────────────────┐
   │  edr CLI                                               │
   │  ├── edr monitor → Slack alerts par anomaly détectée  │
   │  └── edr report → HTML statique → S3 → CloudFront     │
   └────────┬───────────────────────────────────────────────┘
            │
            ▼
   ┌────────────────────────────────────────────────────────┐
   │  CloudFront (HTTPS) :                                  │
   │    • https://abc123.cloudfront.net/elementary/         │
   │    • https://xyz456.cloudfront.net/docs/               │
   └────────────────────────────────────────────────────────┘


   FINOPS PARALLEL TRACK (cron 8h AM daily)
   ─────────────────────────────────────────────────────
   ┌────────────────────────────────────────────────────────┐
   │  snowflake_usage_monitoring DAG                        │
   │  ├── check_warehouse_credits (last 24h, 7d, 30d, MTD) │
   │  ├── check_budget_alerts (vs WAREHOUSE_BUDGETS dict)  │
   │  ├── top_queries_by_credit (top 10 last 24h)          │
   │  └── check_storage_growth (anomaly detection)         │
   │            │                                           │
   │     > 80% MTD → Slack warn                             │
   │     > 100% MTD → Slack error + PagerDuty              │
   └────────────────────────────────────────────────────────┘


   FINOPS PERSISTED (dbt models tag operational)
   ─────────────────────────────────────────────────────
   opr_warehouse_costs_daily : incremental table avec coûts
   opr_query_costs_top       : top 100 queries chères
   opr_storage_growth_trend  : storage trend par database
```

## Highlights Phase 8 (les patterns qui claquent)

### 1. Elementary anomaly detection comme dbt tests natifs

```yaml
- name: fct_orders
  tests:
    - elementary.volume_anomalies:
        time_bucket: {period: day, count: 1}
        training_period: {period: day, count: 14}
        anomaly_sensitivity: 2
    - elementary.dimension_anomalies:
        dimensions: [order_status]
```

Aucune infra séparée à gérer. C'est juste des dbt tests qui s'exécutent dans le même run que `dbt build`. Les résultats sont stockés dans le warehouse, consommables par BI direct.

**Pattern 2026** : observability comme code, versionné avec le projet dbt.

### 2. Slack callbacks Airflow avec rich context

```python
@dag(
    default_args={
        "on_failure_callback": notify_failure_callback,  # ← rich context
    },
    tags=["mcs", "smoke-tests", "validation", "critical"],  # ← @channel mention si "critical"
)
```

Le callback envoie :
- DAG + task name + try N/N
- Exception message
- Lien direct vers la task dans Airflow UI
- Mention `@channel` si DAG tagged `critical`

Plus besoin de chasser les logs via 3 onglets pour comprendre quoi s'est cassé.

### 3. PagerDuty escalation conditionnelle

```python
# Slack pour failures normales (équipe data sur l'horaire)
on_failure_callback=notify_failure_callback

# PagerDuty pour les incidents PROD critiques (réveille on-call la nuit)
if len(critical_fails) >= 2:
    _trigger_pagerduty_incident(verdict)  # ← seulement ici
    _trigger_rollback_workflow(verdict)
```

Tradeoff important : trop de PagerDuty alerts = alert fatigue, on-call ignore les critiques au milieu du bruit. Slack pour le quotidien, PagerDuty pour l'incident vrai.

### 4. CloudFront + S3 pour lineage hosted

```hcl
module "cloudfront_dbt_docs" {
  source = "../../modules/aws/cloudfront-static-site"
  s3_path_prefix = "docs"  # sert s3://bucket/docs/*
}
```

dbt docs hosted sur intranet → équipe BI peut explorer le lineage **sans installer dbt en local**. CFO clique sur `fct_orders` → voit toute la chaîne upstream.

**Pattern OAC** (Origin Access Control) : modern replacement de l'OAI legacy. Bucket S3 reste privé, seul CloudFront peut lire.

### 5. FinOps natif via SNOWFLAKE.ACCOUNT_USAGE

```sql
-- opr_warehouse_costs_daily.sql (incremental)
SELECT
    warehouse_name,
    DATE(start_time) AS usage_date,
    SUM(credits_used) * 3 AS estimated_cost_usd  -- $3/credit Standard
FROM {{ source('snowflake_account_usage', 'WAREHOUSE_METERING_HISTORY') }}
WHERE warehouse_name LIKE 'MCS_%'
```

Le cost monitoring est **un dbt model comme un autre**. Sigma/Tableau peut s'y brancher direct, le CFO a son dashboard FinOps en 1 jour de boulot BI.

### 6. Budget alerts en early warning

Resource monitors Snowflake (Phase 1B) déjà créés = **hard stop** automatique à 100% du budget. Phase 8 ajoute le **early warning à 80%** pour anticiper avant que le warehouse soit suspended.

```python
WAREHOUSE_BUDGETS = {
    "MCS_PROD_DBT_WH": 200,    # credits/mois
    "MCS_PROD_INGEST_WH": 100,
}

if pct >= 100: alert(level="ERROR")  # → Slack + PagerDuty
elif pct >= 80: alert(level="WARN")  # → Slack only
```

### 7. Schema-as-code observability

Tout ce qui est observability est dans le repo : tests Elementary, callbacks Slack, escalation rules, budgets. Aucune config dans une UI tierce qui peut diverger.

## Setup étape par étape

### 1. (Optional) Configurer PagerDuty

```bash
# 1. Créer un PagerDuty service avec integration Events API v2
#    https://support.pagerduty.com/docs/services-and-integrations
# 2. Récupérer la "Integration Key" (32 chars)
# 3. Ajouter aux Astro deployment env vars :

# Dans 03-astro/main.tf, ajouter aux env_var :
{
    key       = "PAGERDUTY_ROUTING_KEY"
    value     = var.pagerduty_routing_key
    is_secret = true
}
```

### 2. Activer Elementary

```bash
cd dbt
dbt deps                              # Installe le package elementary
dbt run --select elementary           # Crée le schema ELEMENTARY + tables
dbt run                               # Run normal — les hooks uploadent les artifacts
dbt test                              # Run normal + anomaly tests Elementary

# Test du CLI edr
pip install elementary-data[snowflake]
edr report --target dev               # Génère un report HTML local
edr monitor --target dev --slack-webhook $SLACK_WEBHOOK_URL
```

### 3. Deploy l'infra CloudFront

```bash
cd infrastructure/01-aws
terraform apply -var="enable_static_hosting=true"

# Récupère les outputs
terraform output dbt_docs_url
terraform output elementary_report_url
terraform output dbt_docs_cloudfront_id
terraform output elementary_cloudfront_id

# Ajoute ces IDs comme GitHub variables (pas secrets)
gh variable set DBT_DOCS_CLOUDFRONT_ID --body "E1234567890"
gh variable set ELEMENTARY_CLOUDFRONT_ID --body "E0987654321"
gh variable set DBT_DOCS_URL --body "https://abc.cloudfront.net/docs/"
gh variable set ELEMENTARY_REPORT_URL --body "https://xyz.cloudfront.net/elementary/"
```

### 4. Trigger les workflows manuellement

```bash
gh workflow run dbt_docs_publish.yml          # Première publication des docs
gh workflow run elementary_observability.yml  # Premier report
```

### 5. Activer le DAG snowflake_usage_monitoring

```bash
# Dans Airflow UI :
# 1. Activer le toggle pour snowflake_usage_monitoring
# 2. Trigger manuel pour première run
# 3. Vérifier dans Snowsight que MCS_DBT_TRANSFORMER a bien
#    GRANT IMPORTED PRIVILEGES ON DATABASE SNOWFLAKE (Phase 1B)
```

## Démos pour entrevue Belron

### Démo 1 : Anomaly detection en action (3 min)

- Show `_elementary_anomaly_tests.yml` → "Anomaly detection comme dbt tests"
- Aller dans Snowflake, insérer 50× les rows habituelles dans fct_orders → spike volume
- `dbt test` → `elementary.volume_anomalies` → fail avec graph dans le report
- Ouvrir Slack → alert reçue avec lien vers Elementary report
- "Pas de Monte Carlo, pas de Datadog data. Tout dans le warehouse, accessible à BI."

### Démo 2 : Slack callback rich context (2 min)

- Casser un DAG volontairement (ex: bad SQL dans une task)
- Wait pour le fail
- Slack reçoit message avec : DAG, task, try N/N, exception, bouton "View in Airflow"
- "1 clic pour aller direct à la task qui a fail"
- Show le tag "critical" sur smoke_tests → "@channel mention sur les critiques"

### Démo 3 : FinOps dashboard (3 min)

- Open Snowsight → MCS_PROD_DWH.OPR.opr_warehouse_costs_daily
- Show les coûts par warehouse par jour, avec environment et workload_type
- "Le CFO peut brancher Sigma là-dessus en 1 heure"
- Show opr_query_costs_top → "Top 100 queries à optimiser"
- "FinOps natif. Pas de Cloudability, pas de Vantage. Juste des dbt models."

### Démo 4 : Budget alerts proactif (2 min)

- Show le DAG snowflake_usage_monitoring → 4 tasks parallèles
- Ouvrir Slack → alert "PROD_DBT_WH at 87% MTD"
- "Resource monitors Snowflake (Phase 1B) sont le hard stop. Ce DAG est l'early warning."
- "PagerDuty si > 100% pour réveiller on-call avant que les BI tools tombent"

### Démo 5 : dbt docs hosted (1 min)

- Open `https://abc.cloudfront.net/docs/`
- Click sur fct_orders → graph lineage complet jusqu'aux sources
- "L'équipe BI explore sans installer dbt en local"
- "Auto-publish à chaque push sur main"

## Coûts attendus Phase 8

| Composant | Coût mensuel |
|---|---|
| Elementary OSS (dbt package) | $0 (package + Snowflake storage marginal) |
| edr CLI runs (30 min/jour) | ~$2 (compute Snowflake) |
| Cost monitoring DAG (15 min/jour) | ~$1 |
| CloudFront 2 distributions | ~$1 (PriceClass_100, US/EU only) |
| S3 storage (docs + reports + history) | <$0.50 |
| Slack webhook | $0 |
| PagerDuty (10 incidents/mois) | $0 (free tier) |
| **Total Phase 8 incremental** | **~$5/mois** |

## Inventaire global après Phase 8 (FINAL)

```
mcs-data-platform/
├── 58 .tf       (Terraform : 4 stacks 00/01/02/03 + 10 modules incl CloudFront)
├── 30 .sql      (dbt models, snapshots, marts, operational, macros, smoke tests)
├── 32 .yml      (workflows + dbt configs + airflow_settings + Elementary tests)
├── 15 .py       (DAGs + helpers + tests Airflow + scripts Slack/PagerDuty)
├── 17 .md       (READMEs + ADRs + 8 PHASE_README)
└── 13 workflows (CI/CD complet end-to-end avec observability)
```

## Limitations connues à mentionner en entrevue

1. **PagerDuty integration nécessite un compte PagerDuty** (free tier OK pour POC)
2. **Elementary OSS vs Cloud** : on utilise OSS (gratuit). Pour Belron à scale (>50 sources), considérer Elementary Cloud ($$ mais column-level lineage automatique + AI agents)
3. **CloudFront global propagation** : changements visibles après 5-15 min même avec invalidation
4. **SNOWFLAKE.ACCOUNT_USAGE latency** : ~3h. OK pour daily monitoring, pas pour real-time

## Roadmap au-delà de Phase 8

Le POC est **complet et démontrable**. Pistes d'extension si Belron veut aller plus loin :

- **Column-level lineage** : Elementary Cloud OU `dbt-column-lineage-extractor`
- **Data contracts** : dbt model contracts + schema validation à l'ingestion
- **Reverse ETL** : Census/Hightouch pour activer les marts vers Salesforce/Marketo
- **MLOps** : Snowflake ML + dbt-ml pour intégrer les feature stores
- **Multi-region** : Snowflake replication + Cross-region failover
- **Self-service BI** : Sigma/Tableau pré-configuré sur les marts MRT

---

**🎉 Phase 8 = la finale. La plateforme est complète et production-ready.**
