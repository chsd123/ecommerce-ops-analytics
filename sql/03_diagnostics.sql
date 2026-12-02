-- Which product categories and sizes generate the highest realized revenue, 
-- unit volume, and Average Order Value (AOV)?

select 
category, 
size, 
sum(case when status = 'Shipped' then amount else 0 end) as realized_revenue, 
sum(case when status = 'Shipped' then qty else 0 end) as unit_volumn,
ROUND(
        SUM(CASE WHEN status = 'Shipped' THEN COALESCE(amount, 0) ELSE 0 END)
        / NULLIF(COUNT(DISTINCT CASE WHEN status = 'Shipped' THEN order_id END), 0),
        2
    ) AS aov
from stg_amazon_orders
group by category, size
order by 3 desc
;

-- ================================================
-- Does Amazon fulfillment (FBA) outperform Merchant fulfillment (FBM) 
-- in order completion and revenue retention?

select fulfilment, ship_service_level,
count(*) as row_count,
sum(count(*)) over() as total_rows,
round(
	sum(case when status = 'Shipped' then amount else 0 end), 2) 
as realized_revenue,
round(
	count(*)*100 / sum(count(*)) over(), 2) 
as order_share,
round(
	sum(is_cancelled) *100/ sum(count(*)) over(), 2) 
as cancel_rate,
round(
	sum(is_returned) *100/ sum(count(*)) over(), 2) 
as return_rate

from stg_amazon_orders
group by fulfilment, ship_service_level
;

-- ================================================
-- Which Indian states and cities drive the bulk of demand, 
-- and where are cancellations or courier failures concentrated?

WITH state_metrics AS (
    SELECT
        ship_state,
        ROUND(
            SUM(CASE WHEN status = 'Shipped' THEN amount ELSE 0 END), 2
        ) AS re_revenue,
        ROUND(
			AVG(AVG(COALESCE(is_cancelled, 0))) OVER () * 100, 2
		) AS company_average,
        ROUND(
            SUM(COALESCE(is_cancelled, 0)) * 100.0 / COUNT(*), 2
        ) AS state_cancel_rate_pct
    FROM stg_amazon_orders
    GROUP BY ship_state
)
SELECT
    ship_state,
    re_revenue,
    company_average,
    state_cancel_rate_pct
FROM state_metrics
WHERE state_cancel_rate_pct > company_average
ORDER BY re_revenue DESC;

-- ================================================
-- How do B2B orders differ from B2C orders on Amazon, 

Select 
	case when b2b = 0  then 'b2b' else 'b2c' end as customer_type,
	count(*),
    sum(case when status = 'Shipped' then amount else 0 end) as total_revenue,
	sum(case when status = 'Shipped' then 1 else 0 end) as total_order,
	round(
		sum(case when status = 'Shipped' then amount else 0 end) / 
		sum(case when status = 'Shipped' then 1 else 0 end), 2
	) as AOV,
    round(
		sum(case when is_cancelled = 1 then 1 else 0 end)*100 / count(*) , 2)
    as cancellation_rate
    
from stg_amazon_orders
group by 1
;

-- and who are the top wholesale buyers internationally?
select customer, count(*) as total_order, sum(gross_amt), sum(pcs), 
	round(avg(rate), 2) as average_rate
from stg_international_orders
group by customer
order by 3 desc
;

-- ================================================
-- Which fast-selling SKUs are about to stock out,

WITH inv_by_sku AS (
    SELECT
        sku,
        SUM(COALESCE(stock, 0)) AS total_stock
    FROM stg_inventory_snapshot
    WHERE sku IS NOT NULL
    GROUP BY sku
)
SELECT
    am.sku,
    SUM(COALESCE(am.qty, 0)) AS total_order,
    COALESCE(inv.total_stock, 0) AS total_stock,
    COALESCE(inv.total_stock, 0) - SUM(COALESCE(am.qty, 0)) AS net_stock_after_orders
FROM stg_amazon_orders am
LEFT JOIN inv_by_sku inv
    ON am.sku = inv.sku
GROUP BY
    am.sku,
	inv.total_stock
ORDER BY net_stock_after_orders ASC;

-- ================================================
-- How are list prices (MRP) positioned across Amazon, Flipkart, 
-- Myntra, and Ajio, and how much markup is added for FBA?

select catalog, category,
round(avg(amazon_fba_mrp),2)as amazon_fba_mrp,
round(avg(amazon_mrp), 2) as avg_amazon_mrp,
round(avg(flipkart_mrp), 2) as flipkart_mrp, 
round(avg(myntra_mrp),2)as myntra_mrp, 
round(avg(ajio_mrp),2)as ajio_mrp
from stg_pricing_may2022
group by catalog, category
;




















