-- =============================================================================
-- Smoke test : SCD2 integrity (pas de versions overlappantes)
-- =============================================================================
-- Pour chaque user_id (ou company_id), vérifie qu'à un point dans le temps
-- donné, il y a EXACTEMENT 1 version active (pas 2 ou 0).
--
-- Si SCD2 est cassé, dim_users.is_current peut retourner plusieurs rows
-- → fct_orders se joindra avec plusieurs versions → row explosion en BI.
-- =============================================================================

WITH users_overlapping_versions AS (
    -- Pour chaque user, count le nombre de versions actives à l'instant t
    SELECT
        user_id,
        COUNT(*) AS active_versions
    FROM {{ database }}.MRT.dim_users
    WHERE is_current
    GROUP BY user_id
    HAVING COUNT(*) > 1
),

users_no_current_version AS (
    -- Pour chaque user, vérifier qu'il y a au moins 1 version courante
    SELECT
        user_id,
        COUNT(CASE WHEN is_current THEN 1 END) AS current_count
    FROM {{ database }}.MRT.dim_users
    GROUP BY user_id
    HAVING COUNT(CASE WHEN is_current THEN 1 END) = 0
),

companies_overlapping_versions AS (
    SELECT
        company_id,
        COUNT(*) AS active_versions
    FROM {{ database }}.MRT.dim_companies
    WHERE is_current
    GROUP BY company_id
    HAVING COUNT(*) > 1
)

SELECT
    'scd2_integrity'       AS smoke_test_name,
    (SELECT COUNT(*) FROM users_overlapping_versions)     AS users_with_multiple_currents,
    (SELECT COUNT(*) FROM users_no_current_version)       AS users_without_current,
    (SELECT COUNT(*) FROM companies_overlapping_versions) AS companies_with_multiple_currents,
    CASE
        WHEN (SELECT COUNT(*) FROM users_overlapping_versions) > 0
          OR (SELECT COUNT(*) FROM users_no_current_version) > 0
          OR (SELECT COUNT(*) FROM companies_overlapping_versions) > 0
            THEN 'FAIL_SCD2_BROKEN'
        ELSE 'PASS'
    END                    AS smoke_test_status
