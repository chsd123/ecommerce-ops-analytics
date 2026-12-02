-- =========================================================
-- 1. Overall Date Range, Null Dates & Missing-Day Summary

select
'Amazon' as channel,
count(*) as total_rows,
sum(order_date is null) as null_dates,
date(max(order_date)) as max_date,
date(min(order_date)) as min_date,
DATEDIFF(MAX(order_date), MIN(order_date)) + 1 AS calendar_span_days
from stg_amazon_orders
union 
select
'international' as channel,
count(*) as total_rows,
sum(order_date is null) as null_dates,
date(max(order_date)) as max_date,
date(min(order_date)) as min_date,
DATEDIFF(MAX(order_date), MIN(order_date)) + 1 AS calendar_span_days
from stg_international_orders
;

-- =========================================================
-- 2. Monthly Row Counts and revenue per month
SELECT
    DATE(order_date) AS order_day,
    COUNT(*) AS row_count,
    ROUND(SUM(amount), 2) AS gross_revenue
FROM stg_amazon_orders
WHERE order_date IS NOT NULL
GROUP BY order_day
ORDER BY order_day;

-- =========================================================
-- 3. Inspect Repeated (order_id, sku) Rows
WITH dup_order_sku AS (
    SELECT
        order_id,
        sku,
        COUNT(*) AS pair_count
    FROM stg_amazon_orders
    GROUP BY order_id, sku
    HAVING COUNT(*) > 1
)
SELECT
    a.order_id,
    a.order_date,
    a.sku,
    a.asin,
    a.status,
    a.courier_status,
    a.qty,
    a.amount,
    a.promotion_ids
FROM stg_amazon_orders a
JOIN dup_order_sku d
    ON a.order_id = d.order_id
   AND a.sku = d.sku
ORDER BY a.order_id, a.sku
LIMIT 30;

-- =========================================================
-- 4. Financial & Quantity Anomaly Scorecard
SELECT
    COUNT(*) AS total_rows,

    -- Amount anomalies
    SUM(amount IS NULL) AS amount_is_null,
    SUM(amount = 0) AS amount_is_zero,
    SUM(amount < 0) AS amount_negative,

    -- Quantity anomalies
    SUM(qty IS NULL) AS qty_is_null,
    SUM(qty = 0) AS qty_is_zero,
    SUM(qty < 0) AS qty_negative,

    -- Cross-field & status anomalies
    SUM(qty = 0 AND amount > 0) AS qty_zero_with_pos_amount,
    SUM(qty > 0 AND (amount IS NULL OR amount = 0)) AS pos_qty_with_null_or_zero_amount,
    SUM(is_cancelled = 1 AND amount > 0) AS cancelled_with_pos_amount,
    SUM(is_cancelled = 1 AND amount IS NULL) AS cancelled_with_null_amount,
    SUM(is_returned = 1 AND amount > 0) AS returned_with_pos_amount,

    -- Revenue exposure (check how much money sits inside edge cases)
    ROUND(SUM(CASE WHEN qty = 0 AND amount > 0 THEN amount ELSE 0 END), 2) AS rev_qty_zero,
    ROUND(SUM(CASE WHEN is_cancelled = 1 AND amount > 0 THEN amount ELSE 0 END), 2) AS rev_cancelled,
    ROUND(SUM(CASE WHEN is_returned = 1 AND amount > 0 THEN amount ELSE 0 END), 2) AS rev_returned
FROM stg_amazon_orders;
