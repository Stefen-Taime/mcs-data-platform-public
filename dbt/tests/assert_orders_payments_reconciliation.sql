-- =============================================================================
-- Singular test : assert que les paiements par order matchent fct_orders
-- =============================================================================
-- Question business : pour chaque order qui apparaît dans fct_orders,
-- la somme des successful payments dans fct_payments doit matcher
-- gross_paid_cents dans fct_orders.
--
-- Si ce test échoue, c'est qu'il y a une desync entre les 2 facts —
-- probablement un problème d'ingestion ou de timing.
--
-- Ce test retourne les rows en erreur. Si le résultat est vide → ✅
-- =============================================================================

WITH orders_summary AS (
    SELECT
        order_id,
        gross_paid_cents AS expected_paid
    FROM {{ ref('fct_orders') }}
    WHERE is_paid
),

payments_summary AS (
    SELECT
        order_id,
        SUM(amount_cents) AS actual_paid
    FROM {{ ref('fct_payments') }}
    WHERE payment_status = 'succeeded'
        AND NOT is_refunded
    GROUP BY order_id
),

reconciliation AS (
    SELECT
        COALESCE(orders_summary.order_id, payments_summary.order_id) AS order_id,
        COALESCE(orders_summary.expected_paid, 0)                    AS expected_paid,
        COALESCE(payments_summary.actual_paid, 0)                    AS actual_paid,
        COALESCE(orders_summary.expected_paid, 0)
            - COALESCE(payments_summary.actual_paid, 0)              AS diff_cents
    FROM orders_summary
    FULL OUTER JOIN payments_summary
        ON orders_summary.order_id = payments_summary.order_id
)

-- Tolérance : 1 cent (rounding sur les conversions de devises possibles)
SELECT *
FROM reconciliation
WHERE ABS(diff_cents) > 1
