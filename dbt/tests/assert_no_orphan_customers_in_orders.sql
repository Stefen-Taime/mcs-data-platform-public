-- =============================================================================
-- Singular test : aucun customer_id dans fct_orders ne doit être orphan
-- =============================================================================
-- Tous les customer_id présents dans fct_orders DOIVENT exister dans dim_users.
--
-- Différent du test "relationships" sur customer_sk parce qu'on teste ici la
-- business key (customer_id) qui devrait toujours matcher, alors que customer_sk
-- peut être NULL pour des late-arriving dimensions.
-- =============================================================================

SELECT
    fct.order_id,
    fct.customer_id,
    'customer_id missing in dim_users' AS error_reason
FROM {{ ref('fct_orders') }} AS fct
LEFT JOIN {{ ref('dim_users') }} AS dim
    ON fct.customer_id = dim.user_id
    AND dim.is_current
WHERE fct.customer_id IS NOT NULL
    AND dim.user_id IS NULL
