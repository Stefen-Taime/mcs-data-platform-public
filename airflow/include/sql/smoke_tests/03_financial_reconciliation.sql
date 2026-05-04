-- =============================================================================
-- Smoke test : reconciliation financière fct_orders vs fct_payments
-- =============================================================================
-- Vérifie qu'aucune order payée n'est désynchronisée avec ses payments.
-- Test critique : si on a des orders sans payments matchés (ou vice versa),
-- les rapports financiers seront incohérents.
--
-- Tolérance : 0.1% des rows. Au-delà, fail.
-- =============================================================================

WITH paid_orders AS (
    SELECT
        order_id,
        gross_paid_cents AS expected_total
    FROM {{ database }}.MRT.fct_orders
    WHERE is_paid AND order_lifecycle_status = 'completed'
),

actual_payments AS (
    SELECT
        order_id,
        SUM(amount_cents) AS actual_total
    FROM {{ database }}.MRT.fct_payments
    WHERE payment_status = 'succeeded'
        AND NOT is_refunded
    GROUP BY order_id
),

reconciliation AS (
    SELECT
        po.order_id,
        po.expected_total,
        ap.actual_total,
        ABS(po.expected_total - COALESCE(ap.actual_total, 0)) AS diff_cents
    FROM paid_orders AS po
    LEFT JOIN actual_payments AS ap
        ON po.order_id = ap.order_id
)

SELECT
    'order_payment_reconciliation' AS smoke_test_name,
    COUNT(*)                       AS total_paid_orders,
    SUM(CASE WHEN diff_cents > 1 THEN 1 ELSE 0 END) AS mismatches,
    SUM(diff_cents)                AS total_diff_cents,
    SUM(diff_cents) / 100.0        AS total_diff_dollars,
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS_NO_DATA'
        WHEN (SUM(CASE WHEN diff_cents > 1 THEN 1 ELSE 0 END) * 1.0 / COUNT(*)) > 0.001
            THEN 'FAIL_RECONCILIATION'
        ELSE 'PASS'
    END                            AS smoke_test_status
FROM reconciliation
