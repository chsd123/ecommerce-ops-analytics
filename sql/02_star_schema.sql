CREATE OR REPLACE VIEW vw_fact_amazon_orders AS
WITH pricing_sku_dedup AS (
    -- Guarantee strictly 1 row per SKU before joining (prevents fan-out)
    SELECT
        sku,
        AVG(CASE WHEN tp > 0 THEN tp END) AS unit_cost_tp
    FROM stg_pricing_may2022
    WHERE sku IS NOT NULL
    GROUP BY sku
)
SELECT
    -- Grain & Foreign vw_fact_amazon_ordersorder_Keys
    a.order_id,
    DATE(a.order_date) AS order_date,
    a.sku,
    a.style,

    -- Operational & Product Attributes
    a.fulfilment,
    a.sales_channel,
    a.ship_service_level,
    a.status,
    a.courier_status,
    a.b2b,
    a.category,
    a.size,
    COALESCE(NULLIF(UPPER(TRIM(a.ship_city)), ''), 'UNKNOWN') AS ship_city,
    CASE UPPER(TRIM(a.ship_state))
        WHEN 'RJ'                     THEN 'Rajasthan'
        WHEN 'RAJSHTHAN'              THEN 'Rajasthan'
        WHEN 'RAJSTHAN'               THEN 'Rajasthan'
        WHEN 'PB'                     THEN 'Punjab'
        WHEN 'PUNJAB/MOHALI/ZIRAKPUR' THEN 'Punjab'
        WHEN 'NEW DELHI'              THEN 'Delhi'
        WHEN 'ORISSA'                 THEN 'Odisha'
        WHEN 'PONDICHERRY'            THEN 'Puducherry'
        WHEN 'NL'                     THEN 'Nagaland'
        WHEN 'AR'                     THEN 'Arunachal Pradesh'
        WHEN 'DADRA AND NAGAR'        THEN 'Dadra and Nagar Haveli and Daman and Diu'
        WHEN 'APO'                    THEN 'Army Post Office (APO)'
        WHEN ''                       THEN 'Unknown'
        ELSE COALESCE(UPPER(TRIM(a.ship_state)), 'Unknown')
    END AS ship_state,
    a.ship_postal_code,
    a.ship_country,

    -- Analytical Flags
    a.is_cancelled,
    a.is_returned,
    CASE
        WHEN a.is_cancelled = 0
         AND a.is_returned = 0
         AND a.qty > 0
         AND a.amount IS NOT NULL
        THEN 1 ELSE 0
    END AS is_realized_sale,
    CASE
        WHEN p.unit_cost_tp IS NOT NULL THEN 1 ELSE 0
    END AS has_cost_data,

    -- Core Numeric Fields
    a.qty,
    a.amount,
    CASE
        WHEN a.is_cancelled = 0
         AND a.is_returned = 0
         AND a.qty > 0
        THEN COALESCE(a.amount, 0)
        ELSE 0
    END AS realized_revenue,

    -- Unit Cost & Line Cost (NULL when unmatched or non-realized)
    ROUND(p.unit_cost_tp, 2) AS unit_cost_tp,
    CASE
        WHEN p.unit_cost_tp IS NOT NULL
         AND a.is_cancelled = 0
         AND a.is_returned = 0
         AND a.qty > 0
        THEN ROUND(a.qty * p.unit_cost_tp, 2)
        ELSE NULL
    END AS realized_line_cost

FROM stg_amazon_orders a
LEFT JOIN pricing_sku_dedup p
    ON a.sku = p.sku;
    
    USE ecommerce_ops;


-- =========================================================
CREATE OR REPLACE VIEW vw_dim_products_inventory AS
SELECT
    sku,
    COALESCE(MAX(NULLIF(UPPER(TRIM(style)), '')), 'Unknown') AS style,
    COALESCE(MAX(NULLIF(UPPER(TRIM(category)), '')), 'Unknown') AS category,
    COALESCE(MAX(NULLIF(UPPER(TRIM(size)), '')), 'Unknown') AS size,
    COALESCE(MAX(NULLIF(TRIM(color), '')), 'Unknown') AS color,
    COALESCE(ROUND(MAX(stock), 0), 0) AS current_stock,
    CASE
        WHEN COALESCE(MAX(stock), 0) <= 0 THEN 'Out of Stock'
        WHEN MAX(stock) <= 10             THEN 'Low Stock (1-10)'
        ELSE 'In Stock (>10)'
    END AS stock_status
FROM stg_inventory_snapshot
WHERE sku IS NOT NULL
  AND TRIM(sku) <> ''
GROUP BY sku;


-- =========================================================
CREATE OR REPLACE VIEW vw_dim_pricing AS
SELECT
    sku,
    COALESCE(MAX(NULLIF(UPPER(TRIM(style)), '')), 'Unknown') AS style,
    COALESCE(MAX(NULLIF(TRIM(catalog), '')), 'Unknown') AS catalog,
    COALESCE(MAX(NULLIF(UPPER(TRIM(category)), '')), 'Unknown') AS category,
    ROUND(AVG(CASE WHEN weight > 0 THEN weight END), 3) AS weight_kg,

    -- Unit cost (Transfer Price) & data-completeness flag
    ROUND(AVG(CASE WHEN tp > 0 THEN tp END), 2) AS unit_cost_tp,
    CASE
        WHEN AVG(CASE WHEN tp > 0 THEN tp END) IS NOT NULL THEN 1 ELSE 0
    END AS has_valid_tp,

    -- Core multi-channel MRPs
    ROUND(AVG(CASE WHEN amazon_mrp > 0 THEN amazon_mrp END), 2) AS amazon_mrp,
    ROUND(AVG(CASE WHEN amazon_fba_mrp > 0 THEN amazon_fba_mrp END), 2) AS amazon_fba_mrp,
    ROUND(AVG(CASE WHEN flipkart_mrp > 0 THEN flipkart_mrp END), 2) AS flipkart_mrp,
    ROUND(AVG(CASE WHEN myntra_mrp > 0 THEN myntra_mrp END), 2) AS myntra_mrp,
    ROUND(AVG(CASE WHEN ajio_mrp > 0 THEN ajio_mrp END), 2) AS ajio_mrp,

    -- Secondary channels & baseline MRPs
    ROUND(AVG(CASE WHEN limeroad_mrp > 0 THEN limeroad_mrp END), 2) AS limeroad_mrp,
    ROUND(AVG(CASE WHEN paytm_mrp > 0 THEN paytm_mrp END), 2) AS paytm_mrp,
    ROUND(AVG(CASE WHEN snapdeal_mrp > 0 THEN snapdeal_mrp END), 2) AS snapdeal_mrp,
    ROUND(AVG(CASE WHEN final_mrp_old > 0 THEN final_mrp_old END), 2) AS final_mrp_old,

    -- Expected Amazon list margin % based on MRP vs. unit cost (TP)
    ROUND(
        (AVG(CASE WHEN amazon_mrp > 0 THEN amazon_mrp END) - AVG(CASE WHEN tp > 0 THEN tp END)) * 100.0
        / NULLIF(AVG(CASE WHEN amazon_mrp > 0 THEN amazon_mrp END), 0),
        2
    ) AS amazon_list_margin_pct
FROM stg_pricing_may2022
WHERE sku IS NOT NULL
  AND TRIM(sku) <> ''
GROUP BY sku;

USE ecommerce_ops;

-- =========================================================

CREATE OR REPLACE VIEW vw_fact_international_orders AS
WITH pricing_sku_dedup AS (
    -- Enforce strictly 1 row per SKU before joining (prevents fan-out)
    SELECT
        sku,
        AVG(CASE WHEN tp > 0 THEN tp END) AS unit_cost_tp
    FROM stg_pricing_may2022
    WHERE sku IS NOT NULL
    GROUP BY sku
)
SELECT
    -- Grain & Foreign Keys (1 row per wholesale order line item)
    DATE(i.order_date) AS order_date,
    DATE_FORMAT(i.order_date, '%Y-%m') AS order_month,
    i.sku,
    COALESCE(NULLIF(UPPER(TRIM(i.style)), ''), 'Unknown') AS style,

    -- Wholesale Customer & Product Attributes
    COALESCE(NULLIF(UPPER(TRIM(i.customer)), ''), 'UNKNOWN') AS customer,
    COALESCE(NULLIF(UPPER(TRIM(i.size)), ''), 'Unknown') AS size,
    'B2B Wholesale Export' AS sales_channel,
    1 AS is_b2b,

    -- Cost Coverage Flag
    CASE
        WHEN p.unit_cost_tp IS NOT NULL THEN 1 ELSE 0
    END AS has_cost_data,

    -- Core Volume, Pricing & Revenue Metrics
    i.pcs AS qty,
    ROUND(i.rate, 2) AS unit_rate,
    ROUND(i.gross_amt, 2) AS realized_revenue,

    -- Unit Cost, Line Cost & Estimated Wholesale Profit (only where TP exists)
    ROUND(p.unit_cost_tp, 2) AS unit_cost_tp,
    CASE
        WHEN p.unit_cost_tp IS NOT NULL
        THEN ROUND(i.pcs * p.unit_cost_tp, 2)
        ELSE NULL
    END AS realized_line_cost,
    CASE
        WHEN p.unit_cost_tp IS NOT NULL
        THEN ROUND(i.gross_amt - (i.pcs * p.unit_cost_tp), 2)
        ELSE NULL
    END AS est_gross_profit

FROM stg_international_orders i
LEFT JOIN pricing_sku_dedup p
    ON i.sku = p.sku;