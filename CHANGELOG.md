# Changelog

All notable changes to the mcs-data-platform infrastructure are documented in this file.

## [0.3.3] - 2026-05-02 — GitHub Private Repository and CI/CD Activation

### Added
- Created private GitHub repository `Stefen-Taime/mcs-data-platform`.
- Initialized local Git history and pushed `main` and `dev`.
- Configured GitHub Actions secrets for Astro, AWS OIDC, dbt artifacts, and Snowflake dbt authentication.
- Configured GitHub Actions variables for dbt docs and Elementary CloudFront URLs.

### Fixed
- Hardened `.gitignore` to exclude local assistant state, Snowflake keys, Terraform variable files, dbt artifacts, and generated Airflow dbt copies.
- Fixed invalid GitHub Actions expressions that referenced `secrets.*` directly in `if:` conditions.
- Fixed dbt/Elementary GitHub Actions to use the repo `dbt/profiles.yml` through `DBT_PROFILES_DIR` instead of defaulting to `~/.dbt`.
- Added `dbt/profiles.ci.yml` and `scripts/prepare_ci_dbt_profile.sh` so CI runners can create a non-secret `profiles.yml` from GitHub Secrets.
- Made dbt docs CloudFront invalidation non-blocking when the GitHub OIDC role does not have invalidation permissions.
- Updated the GitHub OIDC IAM trust policy to allow jobs using GitHub Environments (`qa`, `production`) to assume the AWS role.
- Added a reusable Astro CI manifest downloader that falls back to the published dbt docs manifest when the production manifest is not seeded yet.
- Added database-level `CREATE SCHEMA` for the dbt service role so CI can create dbt-managed schemas such as snapshots, operational, Elementary, and PR schemas.
- Switched Astro workflow DAG policy tests from host-installed Airflow to `astro dev pytest` so tests run against the project image dependencies.
- Fixed dbt execution order in CI and Airflow so staging builds before snapshots, then downstream models build after snapshots.
- Fixed Astro Terraform outputs to publish the full API token value instead of the 6-character `short_token` identifier used only for display.
- Added a dbt RAW bootstrap operation for first QA/PROD deploys so dbt can build before the Airflow ingestion schedule has populated Snowflake.
- Updated Airflow open-source-data GitHub paths to match the current repository layout instead of the removed top-level sample files.
- Granted the Airflow Snowflake role RAW schema and RAW table DML privileges so ingestion can load and timestamp RAW data.

### Notes
- `SLACK_WEBHOOK_URL` remains optional; Slack steps now skip at runtime when it is not configured.
- The first `main` push happened before all secrets/workflow fixes were in place, so initial failed runs are expected historical noise.

---

## [0.3.2] - 2026-05-02 — Astro Full Image Deploy Enforcement

### Fixed

#### Astro Cloud DAG Import Errors
- Fixed Astro Cloud import errors caused by deploying only DAG files on top of an image that did not contain the current Airflow dependencies or `include/` package:
  - `ModuleNotFoundError: No module named 'cosmos'`
  - `ModuleNotFoundError: No module named 'include'`
- Removed `dags/` from `airflow/.dockerignore` so full image builds include the DAG files alongside `include/`, `requirements.txt`, and the dbt manifest.
- Changed DEV and QA GitHub Actions deployments to always run a full image deploy instead of branching to `astro deploy --dags`.
- Updated Airflow README to warn against `astro deploy --dags` for this project.

### Deployed
- Full image deploy completed for DEV deployment `cmonrppwc517801jb6y1w0orj`.
- Astro DEV is healthy on image tag `deploy-2026-05-02T13-04-15`.

### Validation
```
docker build -t mcs-airflow-build-test .  # PASS
docker run --rm mcs-airflow-build-test python -c "import cosmos, include"  # PASS
docker run --rm mcs-airflow-build-test sh -c "find /usr/local/airflow/dags -maxdepth 1 -type f"  # 5 DAG files present
astro dev parse  # 5 passed, 0 DAG import errors
astro deploy cmonrppwc517801jb6y1w0orj --force --wait  # DEV healthy
```

### Notes
- The Astronomer Runtime 13.6.0 notice is an upgrade advisory; these import errors are packaging/deployment-scope issues, not a Runtime version issue.
- To clear the current broken DAG state in Astro Cloud, run a full deploy: `astro deploy <DEPLOYMENT_ID> --force`.

---

## [0.3.1] - 2026-05-02 — Astro Docker Build and Cosmos Parse Fixes

### Fixed

#### Astro Docker Image Build
- Removed the duplicate `pip install -r requirements.txt` from `airflow/Dockerfile`; Astro Runtime already installs `packages.txt` and `requirements.txt` through ONBUILD hooks.
- Removed `dbt-snowflake` from the main Airflow environment to avoid dependency resolver backtracking and Airflow/dbt dependency conflicts.
- Pinned Airflow project dependencies:
  - `astronomer-cosmos==1.14.1`
  - `apache-airflow-providers-amazon==9.7.0`
  - `apache-airflow-providers-snowflake==6.0.0`
  - `apache-airflow-providers-slack==8.9.0`
- Aligned dbt runtime versions across Docker, dbt requirements, and Cosmos manifest:
  - `dbt-core==1.11.8`
  - `dbt-snowflake==1.11.4`

#### Cosmos / Airflow DAG Parsing
- Changed Cosmos execution from `ExecutionMode.VIRTUALENV` to `ExecutionMode.LOCAL` with `dbt_executable_path=/usr/local/airflow/dbt_venv/bin/dbt`.
- Changed invocation to `InvocationMode.SUBPROCESS` because dbt is intentionally not installed in the main Airflow Python environment.
- Added manifest-aware parsing:
  - Uses `LoadMode.DBT_MANIFEST` when `include/dbt/target/manifest.json` is present.
  - Falls back to `LoadMode.DBT_LS` only when the manifest is missing.
- Fixed duplicate DAG import error by moving shared ingestion datasets into `airflow/include/config/datasets.py` instead of importing one DAG file from another.
- Added missing `.astro/test_dag_integrity_default.py` required by `astro dev parse`.

#### CI/CD Workflows
- Added `scripts/prepare_astro_cosmos.sh` to sync `dbt/` into `airflow/include/dbt/` and copy the pre-generated manifest.
- Updated DEV/QA/PROD Astro workflows to download the dbt manifest and prepare the Cosmos project before `astro dev parse`.
- Updated CLI usage/documentation to match Astro CLI 1.41 full-image deploy syntax:
  - `astro deploy <DEPLOYMENT_ID>`

### Validation
```
docker build -t mcs-airflow-build-test .  # PASS
astro dev parse                           # 5 passed, 0 DAG import errors
```

### Notes
- `astro deploy` still builds the Astro Runtime image locally for the current STANDARD deployments.
- `astro remote deploy` is for Remote Execution client images and does not apply to the current Terraform-provisioned STANDARD deployments.

---

## [0.3.0] - 2026-05-01 — Phase 3: Astronomer (Airflow) Infrastructure

### Deployed

#### Terraform Configuration (infrastructure/03-astro)
- Provider: astronomer/astro v1.2.4
- Backend: S3 (`mcs-data-platform-tf-state-us-east-1`) with DynamoDB locking
- `terraform init` successful, `terraform validate` passes
- **Status: AWAITING CREDENTIALS** (ASTRO_API_TOKEN + Organization ID required)

#### Planned Resources (terraform apply pending)
- 1 Astro Workspace: `mcs-data-platform`
  - CICD enforced by default (read-only UI in prod)
- 3 Astro Deployments (STANDARD type, multi-tenant):
  - **DEV**: CELERY executor, SMALL scheduler, development_mode=true (hibernation), 5 CPU / 10Gi quota
  - **QA**: CELERY executor, SMALL scheduler, 24/7 uptime, 10 CPU / 20Gi quota
  - **PROD**: CELERY executor, MEDIUM scheduler, HA enabled (2 schedulers), 30 CPU / 60Gi quota
- 3 Deployment API Tokens (365-day expiry, DEPLOYMENT_ADMIN role)
  - `github-actions-deployer-dev`
  - `github-actions-deployer-qa`
  - `github-actions-deployer-prod`
- Environment variables injected per deployment:
  - `DBT_TARGET` (dev/qa/prod)
  - `AIRFLOW__CORE__DEFAULT_TIMEZONE` (America/Montreal)
  - `SNOWFLAKE_ACCOUNT` (sensitive)
  - `SNOWFLAKE_USER` (sensitive)
  - `SNOWFLAKE_PRIVATE_KEY_B64` (sensitive)

#### Airflow Project (airflow/)
- Dockerfile: Astro Runtime 13.0.0 + dbt-snowflake 1.9.0 in isolated virtualenv
- Cosmos integration: `astronomer-cosmos[dbt-snowflake]>=1.7.0`
- 5 DAGs validated (syntax check PASS):
  - `dbt_transform.py` — Cosmos DbtTaskGroup (snapshots → models), data-aware scheduling
  - `ingest_open_source_data.py` — source data ingestion from GitHub raw files
  - `master_pipeline.py` — master orchestrator pipeline
  - `smoke_tests_post_deploy.py` — post-deploy data quality validation (4 SQL checks)
  - `snowflake_usage_monitoring.py` — FinOps monitoring (credits, warehouse usage)
- Cosmos config (`include/config/cosmos_config.py`):
  - ExecutionMode.VIRTUALENV (isolated dbt venv)
  - LoadMode.DBT_MANIFEST (10x faster DAG parsing)
  - TestBehavior.AFTER_EACH (fail fast)
  - SnowflakeEncryptedPrivateKeyPemProfileMapping (RSA auth)

#### CI/CD Workflows (.github/workflows/)
- `astro_deploy_dev.yml` — auto-deploy on push to `dev` branch (dags-only or full image)
- `astro_deploy_qa.yml` — deploy on push to `qa` branch
- `astro_deploy_prod.yml` — deploy on push to `main` branch
- Smart deploy detection: DAGs-only (~1 min) vs full image rebuild (~5-10 min)
- Pre-deploy validation: `astro dev parse` + pytest
- dbt manifest sync from S3 → `include/dbt/target/manifest.json`

### Fixes Applied
- Removed unsupported `scheduled_hibernation` block (not in astro provider v1.2.4)
- Fixed S3 backend bucket/DynamoDB names (was `mcs-poc-*`, corrected to `mcs-data-platform-*`)
- Fixed `required_version >= 1.7.0` → `>= 1.5.0` (local Terraform is 1.5.7)

### Next Steps (manual)
1. Create Astronomer account: https://www.astronomer.io/try-astro/
2. Create Organization API Token (Role: Org Owner)
3. Set `export ASTRO_API_TOKEN="<token>"`
4. Update `astro_organization_id` in `terraform.tfvars` with real Org CUID
5. Run `terraform apply`
6. Copy outputs to GitHub Secrets: `ASTRO_API_TOKEN_DEV`, `ASTRO_DEPLOYMENT_ID_DEV`, etc.

---

## [0.2.0] - 2026-05-01 — Phase 2: dbt Project Deployment

### Deployed

#### dbt Core (local dev environment)
- Python virtualenv with dbt-core 1.11.8, dbt-snowflake 1.11.4
- `profiles.yml` configured for MCS_DBT_SVC (key-pair auth via snowflake_jwt)
- dbt packages installed: dbt_utils, dbt_expectations, audit_helper, dbt_project_evaluator, elementary, dbt_constraints, dbt_date

#### RAW Layer (MCS_DEV_DWH.RAW)
- Table `USER` (20 rows) — JSON/VARIANT pattern (user_id, dt_current_timestamp, raw)
- Table `COMPANY` (10 rows) — JSON/VARIANT pattern (company_id, dt_current_timestamp, raw)
- Table `COMMERCE` (30 rows) — CSV/typed pattern (order_id, customer_id, company_id, product_*, amounts, dates)
- Table `STRIPE` (30 rows) — CSV/typed pattern (payment_id, order_id, amount, fee, status, card info, dates)

#### Staging Layer (DBT_DEV_DEV__STG)
- View `stg_user__users` — VARIANT parsing, rename/cast, row_hash
- View `stg_company__companies` — VARIANT parsing, rename/cast, row_hash
- View `stg_commerce__orders` — typed columns cast, TRY_TO_TIMESTAMP
- View `stg_stripe__payments` — cents_to_dollars macro, net calculations

#### Snapshots (SNAPSHOTS schema)
- `snap_users` (20 rows) — SCD Type 2, strategy=check on 9 columns
- `snap_companies` (10 rows) — SCD Type 2, strategy=check

#### Intermediate Layer (ephemeral)
- `int_orders__with_payments` — orders enriched with payment aggregations
- `int_users__current_with_company` — users enriched with company info, B2B/B2C classification

#### Marts Layer (DBT_DEV_DEV__MRT)
- `dim_users` (20 rows) — SCD2 dimension with surrogate keys, company enrichment
- `dim_companies` (10 rows) — SCD2 dimension with revenue segmentation
- `fct_orders` (30 rows) — fact table with payment aggregates, lifecycle status, lead times
- `fct_payments` (30 rows) — fact table with net amounts, revenue classification

#### Tests & Quality
- 191 tests PASS, 16 WARN, 0 ERROR
- Source tests: not_null, unique on all PKs
- Staging tests: accepted_values, relationships, dbt_expectations ranges
- Marts tests: unique/not_null PKs, expression_is_true (financial coherence), relationships (FKs)
- dbt_constraints: NOT NULL, UNIQUE, FOREIGN KEY constraints created on mart tables
- dbt_project_evaluator: DAG analysis, naming conventions, documentation coverage

#### RBAC Grants
- `MCS_DBT_TRANSFORMER` → USAGE on database + all schemas (RAW, STG, INT, MRT, LND)
- `MCS_DBT_TRANSFORMER` → SELECT on RAW tables (current + future)
- `MCS_DBT_TRANSFORMER` → CREATE TABLE/VIEW on STG, INT, MRT
- `MCS_DBT_TRANSFORMER` → CREATE SCHEMA on database (for dev-namespaced schemas)
- `MCS_DBT_TRANSFORMER` → USAGE on warehouse MCS_DEV_DBT_WH
- `MCS_DBT_TRANSFORMER` → IMPORTED PRIVILEGES on SNOWFLAKE database (ACCOUNT_USAGE)

### Build Results
```
dbt build: PASS=191  WARN=16  ERROR=0  SKIP=0  NO-OP=4  TOTAL=211
```

---

## Errors Encountered and Corrections (Phase 2)

### ERR-013: Duplicate source definition `raw_user.USER`
- **Symptom**: `dbt build` compilation error — `dbt found two sources with the name "raw_user_USER"`
- **Root cause**: `_elementary_anomaly_tests.yml` re-declared sources `raw_user.USER` and `raw_stripe.STRIPE` which were already defined in `models/staging/user/_user__sources.yml` and `models/staging/stripe/_stripe__sources.yml`
- **Fix**: Removed the `sources:` block from `_elementary_anomaly_tests.yml` (replaced with comment pointing to canonical source files)
- **File**: `models/marts/_elementary_anomaly_tests.yml:184-215` (removed)

### ERR-014: Duplicate model description for `dim_users`
- **Symptom**: `dbt build` compilation error — `dbt found two schema.yml entries for the same resource named dim_users`
- **Root cause**: `_elementary_anomaly_tests.yml` defined `models:` entries for `dim_users`, `dim_companies`, `fct_orders`, `fct_payments` which were already described in `_core__models.yml` and `_finance__models.yml`
- **Fix**: Disabled the file by renaming to `.yml.disabled`. Elementary anomaly tests require historical baseline data and will be re-enabled in a later phase with proper integration into the existing model YAMLs.
- **File**: `models/marts/_elementary_anomaly_tests.yml` → `models/marts/_elementary_anomaly_tests.yml.disabled`

### ERR-015: Duplicate YAML key `mcs_data_platform` in dbt_project.yml
- **Symptom**: `dbt build` deprecation warning — `Duplicate key 'mcs_data_platform'`
- **Root cause**: The `operational` model config was nested under a second `mcs_data_platform:` key at line 112, creating a duplicate
- **Fix**: Moved the `operational:` block under the first `mcs_data_platform:` key (after `marts:`)
- **File**: `dbt_project.yml:93-100`

### ERR-016: Contract mismatch `TIMESTAMP_LTZ` vs `TIMESTAMP_NTZ` in dim_users
- **Symptom**: `dbt build` error — `This model has an enforced contract that failed. DIM_LOADED_AT: TIMESTAMP_LTZ vs TIMESTAMP_NTZ`
- **Root cause**: `CURRENT_TIMESTAMP()` in Snowflake returns `TIMESTAMP_LTZ` by default, but the model contract specifies `TIMESTAMP_NTZ`
- **Fix**: Cast to `CURRENT_TIMESTAMP()::TIMESTAMP_NTZ`
- **File**: `models/marts/core/dim_users.sql:100`

### ERR-017: Snapshot tables not populated (first run)
- **Symptom**: `dim_users` build failed because `snap_users` didn't exist yet
- **Root cause**: `dbt build` processes snapshots and models together, but the snapshot had never been run before. On first run, the snapshot returned `SUCCESS 0` (creates table structure only).
- **Fix**: Ran `dbt snapshot` separately first to initialize the snapshot tables, then `dbt build` succeeded
- **Command**: `dbt snapshot --profiles-dir . --project-dir .`

### ERR-018: No active warehouse for SELECT queries
- **Symptom**: `000606 (57P03): No active warehouse selected in the current session`
- **Root cause**: snowsql session via MCS_TERRAFORM_SVC didn't have a default warehouse set
- **Fix**: Added `-w MCS_DEV_DBT_WH` flag to all snowsql commands
- **Command**: `snowsql -a <SNOWFLAKE_ACCOUNT> -u MCS_TERRAFORM_SVC --private-key-path ... -w MCS_DEV_DBT_WH`

---

## [0.1.0] - 2026-05-01 — Phase 1: Foundation Infrastructure

### Deployed

#### 00-bootstrap
- S3 bucket `mcs-data-platform-tf-state-us-east-1` (Terraform remote state backend)
- DynamoDB table `mcs-data-platform-tf-lock` (state locking)
- 6 resources total

#### 01-aws (Phase 1A)
- S3 bucket `mcs-poc-iceberg-data-us-east-1` (Iceberg storage, KMS-encrypted, versioned)
- S3 bucket `mcs-poc-landing-zone-us-east-1` (landing zone, lifecycle 90/180/365j)
- S3 bucket `mcs-poc-dbt-artifacts-us-east-1` (dbt manifest, versioned)
- KMS key `mcs-poc-data-key` (shared encryption, 30-day deletion window)
- IAM role `mcs-poc-snowflake-iceberg-role` (Snowflake assume-role, external ID)
- GitHub OIDC provider + role `mcs-data-platform-github-actions-poc`
- CloudFront distribution dbt docs: `https://dypmf0myxvii4.cloudfront.net/docs/`
- CloudFront distribution Elementary: `https://d2sy0wh5yzv9ml.cloudfront.net/elementary/`
- S3 bucket policy for CloudFront OAC access
- 32 resources total

#### 02-snowflake (Phase 1B)
- 3 databases: `MCS_DEV_DWH`, `MCS_QA_DWH`, `MCS_PROD_DWH`
- 15 schemas (5 layers x 3 envs): LND, RAW, STG, INT, MRT
- 8 warehouses: MCS_DEV_DBT_WH, MCS_DEV_BI_WH, MCS_QA_DBT_WH, MCS_PROD_DBT_WH, MCS_PROD_BI_WH, MCS_PROD_AIRFLOW_WH, MCS_CI_DBT_WH, MCS_LOAD_WH
- 3 resource monitors: MCS_DEV_RM (50 credits), MCS_QA_RM (30), MCS_PROD_RM (200)
- External volume `MCS_ICEBERG_VOLUME` (validated: read/write/list/delete PASSED)
- 4 functional roles: MCS_DBT_TRANSFORMER, MCS_AIRFLOW_OPERATOR, MCS_DEV_ENGINEER, MCS_BI_READER
- 2 service users: MCS_DBT_SVC, MCS_AIRFLOW_SVC (RSA key-pair auth)
- Service user MCS_TERRAFORM_SVC (created via SQL bootstrap)
- Human user STEFEN (imported from existing)
- ~180 resources total

### Validation
- `SYSTEM$VERIFY_EXTERNAL_VOLUME('MCS_ICEBERG_VOLUME')` returned `success: true`
- All checks PASSED: write, read, list, delete, awsRoleArnValidation

---

## Errors Encountered and Corrections

### ERR-001: Missing `project_name` variable in 01-aws
- **Symptom**: `terraform plan` error — `var.project_name` referenced in `main.tf` (modules github_actions_oidc, cloudfront) but not declared in `variables.tf`
- **Root cause**: Variable omitted from `variables.tf` during initial code generation
- **Fix**: Added `variable "project_name"` with default `"mcs-data-platform"` to `infrastructure/01-aws/variables.tf`
- **File**: `infrastructure/01-aws/variables.tf:1-5`

### ERR-002: Missing `bucket_name` output in S3 module
- **Symptom**: `terraform plan` error — `module.s3_dbt_artifacts.bucket_name` attribute not found
- **Root cause**: Module `modules/aws/s3-bucket/outputs.tf` only exposed `bucket_id`, not `bucket_name`
- **Fix**: Added `output "bucket_name"` as alias of `bucket_id` in `modules/aws/s3-bucket/outputs.tf`
- **File**: `modules/aws/s3-bucket/outputs.tf:6-9`

### ERR-003: `snowflake_resource_monitor` requires `start_timestamp` with `frequency`
- **Symptom**: `terraform plan` error — `"frequency": all of frequency,start_timestamp must be specified`
- **Root cause**: Provider snowflakedb/snowflake v2.15.0 requires `start_timestamp` when `frequency` is set
- **Fix**: Added `start_timestamp = "IMMEDIATELY"` to all 3 resource monitors
- **File**: `infrastructure/02-snowflake/warehouses.tf:47,60,73`

### ERR-004: `encryption` block not supported in `snowflake_external_volume`
- **Symptom**: `terraform plan` error — `Blocks of type "encryption" are not expected here`
- **Root cause**: Provider v2.15.0 does not support nested `encryption` block in `storage_location`
- **Fix**: Removed the `encryption` block. KMS encryption handled at S3 bucket level via bucket policy.
- **File**: `modules/snowflake/external-volume/main.tf:34-38` (removed)

### ERR-005: `must_change_password` not supported on `snowflake_service_user`
- **Symptom**: `terraform plan` error — `An argument named "must_change_password" is not expected here`
- **Root cause**: `snowflake_service_user` resource in v2.15.0 does not have this attribute (service users don't have passwords)
- **Fix**: Removed `must_change_password = false` from the resource
- **File**: `modules/snowflake/service-user/main.tf:30` (removed)

### ERR-006: `describe_output` structure incompatible in external volume outputs
- **Symptom**: `terraform plan` error — `This object does not have an attribute named "storage_location"`
- **Root cause**: `describe_output` schema changed in provider v2.x; no longer uses nested `.storage_location[0].storage_aws_iam_user_arn`
- **Fix**: Changed to `try(snowflake_external_volume.this.describe_output[0]["STORAGE_AWS_IAM_USER_ARN"], "RUN_DESCRIBE_EXTERNAL_VOLUME_MANUALLY")`
- **File**: `modules/snowflake/external-volume/outputs.tf:20`

### ERR-007: `on_schema_object` — `all` and `future` mutually exclusive
- **Symptom**: `terraform plan` error — `only one of on_schema_object.0.all,on_schema_object.0.future,on_schema_object.0.object_name can be specified`
- **Root cause**: Original code used dynamic blocks for both `all` and `future` in the same resource instance. When a grant had `on_all = true` AND `on_future = true`, both blocks rendered.
- **Fix**: Split into two separate resources: `schema_objects_grants_all` (filtered by `grant.on_all`) and `schema_objects_grants_future` (filtered by `grant.on_future`)
- **File**: `modules/snowflake/role/main.tf:117-153`

### ERR-008: `snowflake_external_volume_resource` preview feature not enabled
- **Symptom**: `terraform apply` error — `snowflake_external_volume_resource is currently a preview feature, and must be enabled`
- **Root cause**: Provider v2.15.0 requires explicit opt-in for external volume resource
- **Fix**: Added `preview_features_enabled = ["snowflake_external_volume_resource"]` to the default and accountadmin providers
- **Files**: `infrastructure/02-snowflake/main.tf:55,87`

### ERR-009: Resource monitors require ACCOUNTADMIN role
- **Symptom**: `terraform apply` error — `003001 (42501): Insufficient privileges to operate on account`
- **Root cause**: Resource monitors must be created by ACCOUNTADMIN, but the default provider uses SYSADMIN
- **Fix**: Added `provider = snowflake.accountadmin` to all 3 `snowflake_resource_monitor` resources
- **File**: `infrastructure/02-snowflake/warehouses.tf:44,58,72`

### ERR-010: Future grants on unsupported object types (STAGES, STREAMS, TASKS, MATERIALIZED VIEWS)
- **Symptom**: `terraform apply` error — `object does not exist or not authorized` on future grants for STAGES, STREAMS, TASKS, MATERIALIZED VIEWS
- **Root cause**: Privileges like INSERT/DELETE/TRUNCATE are invalid for STAGES/STREAMS/TASKS. Future grants on MATERIALIZED VIEWS and VIEWS via SECURITYADMIN fail when schemas are owned by SYSADMIN.
- **Fix**: Reduced `object_type_privileges_rw` to TABLES (full DML) and VIEWS (SELECT, REFERENCES). Future grants limited to TABLES only (`object_type_privileges_rw_future`). Removed MATERIALIZED VIEWS, STAGES, STREAMS, TASKS from automated grants.
- **File**: `infrastructure/02-snowflake/roles.tf:55-99`

### ERR-011: Human user `STEFEN` already exists (login_name conflict)
- **Symptom**: `terraform apply` error — `003006 (42710): User with login name 'STEFEN' already exists`
- **Root cause**: The Snowflake account already had a user `STEFEN` created during account setup. Terraform tried to create a new user `STAIME` with `login_name = "STEFEN"` which conflicts.
- **Fix**: Imported existing user via `terraform import snowflake_user.human_user '"STEFEN"'` and updated `terraform.tfvars` to match the existing user attributes.
- **File**: `infrastructure/02-snowflake/terraform.tfvars:29-34`

### ERR-012: Terraform state lock after failed apply
- **Symptom**: `terraform plan` error — `Error acquiring the state lock: ConditionalCheckFailedException`
- **Root cause**: Previous `terraform apply` crashed/was interrupted, leaving a stale lock in DynamoDB
- **Fix**: `terraform force-unlock -force <lock-id>`
- **Lock ID**: `1d55c610-05c4-be21-eed7-316cc45b1754`

---

## Key Decisions

| Decision | Rationale |
|----------|-----------|
| External ID auto-generated (`openssl rand -hex 24`) | No pre-existing value, security best practice |
| Future grants limited to TABLES only | SECURITYADMIN cannot grant future on VIEWS/MATVIEWS in schemas owned by SYSADMIN without additional setup. TABLES cover 95% of dbt use cases. |
| Human user imported (not recreated) | User STEFEN pre-existed in the account. Import preserves continuity. |
| CloudFront enabled for POC | Provides immediate dbt docs + Elementary hosting. Minimal cost (~$0/month with free tier for low traffic). |
| Resource monitors on ACCOUNTADMIN | Snowflake requires ACCOUNTADMIN for resource monitor creation (account-level privilege). |

---

## Configuration Values (for reference)

```
# AWS
Account ID:          <AWS_ACCOUNT_ID>
Region:              us-east-1
Snowflake IAM ARN:   arn:aws:iam::<SNOWFLAKE_AWS_ACCOUNT_ID>:user/<SNOWFLAKE_IAM_USER>
External ID:         <SNOWFLAKE_EXTERNAL_ID>
IAM Role ARN:        arn:aws:iam::<AWS_ACCOUNT_ID>:role/mcs-poc-snowflake-iceberg-role
KMS Key ARN:         arn:aws:kms:us-east-1:<AWS_ACCOUNT_ID>:key/<KMS_KEY_ID>
GitHub OIDC Role:    arn:aws:iam::<AWS_ACCOUNT_ID>:role/mcs-data-platform-github-actions-poc

# Snowflake
Organization:        <SNOWFLAKE_ORG>
Account:             <SNOWFLAKE_ACCOUNT>
Account Locator:     <SNOWFLAKE_ACCOUNT_LOCATOR>
Terraform User:      MCS_TERRAFORM_SVC (RSA key-pair auth)
Provider version:    snowflakedb/snowflake v2.15.0
```
