# Style Guide — mcs-data-platform-dbt

Conventions de code SQL et dbt pour le projet.

Inspiré de [dbt's official style guide](https://github.com/dbt-labs/corp/blob/main/dbt_style_guide.md)
et adapté à notre stack Snowflake.

## Règles fondamentales

### 1. Casse

- **Mots-clés SQL en MAJUSCULES** : `SELECT`, `FROM`, `WHERE`, `JOIN`, `WITH`...
- **Identifiants en lowercase** : `user_id`, `order_date`, `total_amount_cents`
- **Fonctions en MAJUSCULES** : `COALESCE()`, `DATE_TRUNC()`, `CAST()`

### 2. Indentation

- **4 espaces** (pas de tabs)
- Indenter les CTEs après le keyword `WITH` :

```sql
WITH source AS (
    SELECT *
    FROM {{ source('raw_user', 'USER') }}
),

renamed AS (
    SELECT
        user_id,
        email
    FROM source
)

SELECT *
FROM renamed
```

### 3. Longueur de ligne

- **Max 120 caractères**
- Si une ligne dépasse, casser sur les keywords ou virgules

### 4. CTEs (Common Table Expressions)

**TOUJOURS utiliser des CTEs**, jamais de subqueries.

✅ Bon :
```sql
WITH active_users AS (
    SELECT *
    FROM {{ ref('stg_user__users') }}
    WHERE registered_at >= '2024-01-01'
),

aggregated AS (
    SELECT
        address_country,
        COUNT(*) AS user_count
    FROM active_users
    GROUP BY address_country
)

SELECT *
FROM aggregated
```

❌ Mauvais :
```sql
SELECT
    address_country,
    COUNT(*) AS user_count
FROM (
    SELECT *
    FROM {{ ref('stg_user__users') }}
    WHERE registered_at >= '2024-01-01'
) AS subq
GROUP BY address_country
```

### 5. Aliases

- **Toujours expliciter `AS`** dans les SELECT : `column_name AS new_name`
- **Pas obligatoire dans les FROM** : `FROM raw_users u` est OK

### 6. JOINs

- **Toujours qualifier les colonnes** dans les joins multi-tables : `users.user_id`
- **Toujours préciser le type de join** : `INNER JOIN`, `LEFT JOIN` (pas juste `JOIN`)
- **Mettre `ON` sur la même ligne** que le `JOIN` si possible :

```sql
LEFT JOIN {{ ref('stg_stripe__payments') }} AS payments
    ON orders.order_id = payments.order_id
```

### 7. Virgules

- **Trailing commas** (à la fin des lignes), pas leading

✅ Bon :
```sql
SELECT
    user_id,
    email,
    first_name
FROM users
```

❌ Mauvais :
```sql
SELECT
    user_id
    , email
    , first_name
FROM users
```

### 8. Ordre des colonnes dans les SELECT

Conventionnel mais utile :

1. Identifiants (`user_id`, `order_id`)
2. Foreign keys (`customer_id`, `company_id`)
3. Champs descriptifs (noms, emails, adresses)
4. Champs numériques (montants, quantités)
5. Status / flags (`is_active`, `payment_status`)
6. Dates / timestamps
7. Métadonnées (`ingested_at`, `row_hash`)

### 9. Types de données

**Toujours caster explicitement** depuis les sources :

```sql
SELECT
    user_id::VARCHAR                    AS user_id,
    raw:age::NUMBER(3, 0)               AS age,
    TRY_TO_TIMESTAMP(raw:created_at)    AS created_at
FROM source
```

Préférer `TRY_TO_*` à `TO_*` pour les conversions de string vers types : `TRY_TO_TIMESTAMP`, `TRY_TO_DATE`, `TRY_TO_NUMBER`. Évite les erreurs sur des données malformées.

### 10. NULL handling

- **`COALESCE()` plutôt que `IFNULL()`** (standard SQL)
- **Toujours filtrer les NULL en final** dans les staging models si la PK peut être NULL

```sql
SELECT *
FROM renamed
WHERE user_id IS NOT NULL
```

## Conventions dbt-spécifiques

### Configurations

- **Configurer dans `dbt_project.yml`** par directory plutôt que par modèle (DRY)
- **Override seulement si exception** :

```sql
-- Dans le modèle, seulement si différent du default
{{ config(materialized='incremental', unique_key='order_id') }}
```

### refs et sources

- **TOUJOURS utiliser `{{ ref() }}` ou `{{ source() }}`** — JAMAIS de hardcode `database.schema.table`
- C'est ce qui permet à dbt de construire le DAG

### Documentation

- **Description obligatoire** sur chaque modèle (enforce par dbt-checkpoint en pre-commit)
- **Description obligatoire** sur chaque PK et FK
- Préférer des markdown blocks pour les descriptions longues :

```yaml
- name: fct_orders
  description: |
    Table de faits des orders. 1 row = 1 order.

    Inclut tous les status (pending, confirmed, shipped, delivered, cancelled).
    Pour avoir seulement les orders complétées, filtrer sur order_status = 'delivered'.
```

### Tests

- **Tests sur YAML** plutôt que tests singuliers SQL quand possible (plus déclaratif)
- **Tests obligatoires sur PK** : `unique` + `not_null` (severity = error)
- **Tests sur FK** : `relationships` (severity = warn minimum)
- **Tests métier** : utiliser `dbt_expectations.expect_*`

### Materialization

| Layer | Default |
|---|---|
| `staging/` | `view` |
| `intermediate/` | `ephemeral` |
| `marts/` | `table` |
| Marts > 1M rows avec changements daily | `incremental` |

### Incremental models

```sql
{{ config(
    materialized='incremental',
    unique_key='order_id',
    on_schema_change='append_new_columns'
) }}

SELECT *
FROM {{ ref('stg_commerce__orders') }}
{% if is_incremental() %}
WHERE ingested_at > (SELECT MAX(ingested_at) FROM {{ this }})
{% endif %}
```

## Commit messages

Convention [Conventional Commits](https://www.conventionalcommits.org/) :

- `feat:` nouveau modèle ou feature
- `fix:` correction de bug dans un modèle
- `refactor:` refactoring sans changement de logique métier
- `test:` ajout/modif de tests
- `docs:` documentation seulement
- `chore:` tâches mineures (deps update, config, etc.)

Exemples :
- `feat: add fct_payments mart with refund logic`
- `fix: correct timezone handling in stg_commerce__orders`
- `refactor: split int_orders into 2 intermediate models`
