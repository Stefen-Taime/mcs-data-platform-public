{{
    config(
        materialized='ephemeral',
        tags=['intermediate', 'customers']
    )
}}

-- =============================================================================
-- Intermediate : users avec leur company B2B (lookup actuel seulement)
-- =============================================================================
-- Pour dim_users, on enrichit avec l'info de la company à laquelle le user est
-- rattaché (lookup via les orders existantes).
--
-- Note : on prend la company "principale" du user = celle qui apparaît le plus
-- souvent dans ses orders. C'est une heuristique, à raffiner selon le métier.
-- =============================================================================

WITH users AS (
    SELECT *
    FROM {{ ref('stg_user__users') }}
),

orders AS (
    SELECT
        customer_id,
        company_id
    FROM {{ ref('stg_commerce__orders') }}
    WHERE company_id IS NOT NULL  -- on s'intéresse seulement aux B2B orders
),

companies AS (
    SELECT *
    FROM {{ ref('stg_company__companies') }}
),

-- Pour chaque user, trouve sa company principale (la plus fréquente dans ses orders)
user_primary_company AS (
    SELECT
        customer_id  AS user_id,
        company_id,
        ROW_NUMBER() OVER (
            PARTITION BY customer_id
            ORDER BY COUNT(*) DESC, company_id
        ) AS rn
    FROM orders
    GROUP BY customer_id, company_id
),

primary_company AS (
    SELECT
        user_id,
        company_id
    FROM user_primary_company
    WHERE rn = 1
),

joined AS (
    SELECT
        users.*,
        primary_company.company_id              AS primary_company_id,
        companies.company_name                  AS primary_company_name,
        companies.industry                      AS primary_company_industry,
        companies.company_size_band             AS primary_company_size_band,
        CASE
            WHEN primary_company.company_id IS NOT NULL THEN 'B2B'
            ELSE 'B2C'
        END                                     AS customer_type
    FROM users
    LEFT JOIN primary_company
        ON users.user_id = primary_company.user_id
    LEFT JOIN companies
        ON primary_company.company_id = companies.company_id
)

SELECT *
FROM joined
