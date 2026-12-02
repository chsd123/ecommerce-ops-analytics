# End-to-End E-Commerce Operations Analytics Pipeline

An end-to-end data engineering and business intelligence project analyzing domestic retail (B2C/B2B) and international wholesale export operations. Raw CSV exports are cleaned, validated, and quarantined in **Python**, modeled in **MySQL**, and visualized in an interactive 3-page **Power BI** dashboard powered by custom **DAX** measures.

---
## Architecture Overview

```text
┌─────────────────────────┐     ┌──────────────────────────────────┐     ┌─────────────────────────────┐
│     Raw CSV Exports     │     │    Python ETL & Quality Audit    │     │      MySQL Data Model       │
│  • Amazon Sale Report   │────▶│  • pandas & SQLAlchemy           │────▶│  • ecommerce_ops schema    │
│  • International Sales  │     │  • Key & date standardization    │     │  • 1-row-per-SKU dimensions │
│  • Inventory Snapshot   │     │  • Malformed-row quarantine      │     │  • SQL KPI & window queries │
│  • Multi-Channel MRP    │     │  • .env credential isolation     │     │    (CTE, LAG, SUM OVER)     │
└─────────────────────────┘     └──────────────────────────────────┘     └──────────────┬──────────────┘
                                                                                        │
                                                                                        ▼
                                                                         ┌─────────────────────────────┐
                                                                         │    Power BI & DAX Layer     │
                                                                         │  • Galaxy / Star Schema     │
                                                                         │  • Custom _Measures table   │
                                                                         │  • 3-Page Executive Report  │
                                                                         └─────────────────────────────┘
```
---
## Data Sources & Schema Design
Four operational datasets are ingested into the ecommerce_ops MySQL database and modeled into a Star / Galaxy Schema alongside a dedicated DAX Dim_Date calendar table:
![Star Schema Data Model](dashboard/data_model_star_schema.png)


---
## Core DAX Measures
Realized Revenue = 
CALCULATE(
    SUM(stg_amazon_orders[amount]),
    stg_amazon_orders[is_cancelled] = 0,
    stg_amazon_orders[is_returned] = 0,
    stg_amazon_orders[qty] > 0
)

Cancellation Rate % = 
DIVIDE(
    CALCULATE(DISTINCTCOUNT(stg_amazon_orders[order_id]), stg_amazon_orders[is_cancelled] = 1),
    DISTINCTCOUNT(stg_amazon_orders[order_id]),
    0
)

Est. Gross Margin % = 
VAR CostCoveredRev =
    CALCULATE(
        SUM(stg_amazon_orders[amount]),
        stg_amazon_orders[is_cancelled] = 0,
        stg_amazon_orders[is_returned] = 0,
        stg_amazon_orders[qty] > 0,
        stg_pricing_may2022[tp] > 0
    )
VAR TotalLineCost =
    SUMX(
        FILTER(
            stg_amazon_orders,
            stg_amazon_orders[is_cancelled] = 0 &&
            stg_amazon_orders[is_returned] = 0 &&
            stg_amazon_orders[qty] > 0 &&
            RELATED(stg_pricing_may2022[tp]) > 0
        ),
        stg_amazon_orders[qty] * RELATED(stg_pricing_may2022[tp])
    )
RETURN
DIVIDE(CostCoveredRev - TotalLineCost, CostCoveredRev, BLANK())

B2B Weighted Avg Rate = 
DIVIDE(SUM(stg_international_orders[gross_amt]), SUM(stg_international_orders[pcs]), 0)


---
## Dashboard Overview
1. Executive Overview
Tracks overall Realized Revenue, Total Orders, Average Order Value (AOV), and Cancellation Rate %, alongside April–June monthly trends, top revenue-generating product categories, and fulfillment performance (Amazon FBA vs. Merchant FBM and B2C vs. B2B).
![Executive Overview](dashboard/page1_executive_overview.png)

2. Product, Margin & Inventory
Evaluates category and size profitability using transfer-price unit costs (tp), compares realized selling prices against Amazon MRP.
![Product, Margin & Inventory](dashboard/page2_product_margin_inventory.png)

3. Geography & B2B Export
Maps domestic demand and cancellation hotspots across Indian states (ship_state) and ranks international B2B wholesale buyers by export revenue (gross_amt), piece volume (pcs), and quantity-weighted unit rate.
![Geography & B2B Export](dashboard/page3_geography_b2b_export.png)

## Key Business Findings & Actionable Recommendations

* **Core Product Concentration (77.0% of Revenue):** Total domestic `Realized Revenue` reached **₹70.29M** (`70,288,835`), heavily taken by two apparel categories: **Set** (**₹35.03M**, **49.8%**) and **Kurta** (**₹19.08M**, **27.1%**), followed by **Western Dress** (**₹9.96M**, **14.2%**) and **Top** (**₹4.84M**, **6.9%**).
  * *Recommendation:* Protect inventory depth on top-selling Set and Kurta SKUs first, and bundle slow-moving accessories (**Dupatta** at ₹915 and **Saree** at ₹113.7K) as cross-sell add-ons at checkout.
* **Size Demand Curve & Plus-Size Niche:** Core sizes **M** (**₹12.33M**), **L** (**₹11.83M**), **XL** (**₹11.16M**), **XXL** (**₹9.60M**), and **S** (**₹9.44M**) generate **77.3%** of total revenue, while extended plus-sizes (**3XL–6XL**, **₹9.53M** combined) sell almost exclusively in **Set** and **Kurta**.
  * *Recommendation:* Allocate ~75% of warehouse safety stock to `S–XXL` across all lines, and restrict `3XL–6XL` production runs strictly to Set and Kurta styles to avoid deadstock.
* **FBA Dominance in Domestic B2B Orders:** **Amazon FBA** fulfilled roughly **2×** as many domestic B2B orders as **Merchant (FBM)** (~582 vs. ~290 orders), signaling strong business-buyer preference for Prime/FBA shipping reliability.
  * *Recommendation:* Migrate high-volume Merchant-fulfilled SKUs into FBA ahead of peak quarters to capture B2B repeat demand.
* **International B2B Wholesale Concentration:** Export revenue is heavily concentrated on **Mulberries Boutique** (~₹1.6M+), **Amani Concept Trading LLC (Kapda)** (**₹930.5K** across **1,839 pcs**), and **Vaharsha Boutique** (~₹0.6M).
  * *Recommendation:* Introduce tiered volume rebates and dedicated account management for the top 10 wholesale buyers to lock in repeat quarterly purchase orders.

---
## Repository Structure

```text
ecommerce-ops-analytics/
├── dashboard/
│   ├── ecommerce_ops_analytics.pbix       # Interactive Power BI Desktop report
│   ├── ecommerce_ops_report.pdf           # Static PDF export of all 3 report pages
│   ├── data_model_star_schema.png         # Power BI Model View screenshot
│   ├── page1_executive_overview.png       # Page 1: Executive KPIs & MoM trends
│   ├── page2_product_margin_inventory.png # Page 2: Category margins & stockout risks
│   └── page3_geography_b2b_export.png     # Page 3: Indian state map & B2B buyers
├── data/
│   └── raw/                               # Local raw CSV exports (gitignored)
├── python/
│   └── etl_clean_load.ipynb               # Pandas cleaning, validation & MySQL load
├── sql/
│   ├── 01_qa_audit.sql                    # Row counts, null-date & duplicate SKU checks
│   ├── 02_star_schema.sql                 # Fact/dimension views & revenue/AOV aggregations
│   └── 03_diagnostics.sql                 # MoM trends (LAG), stockout & fan-out checks
├── .gitignore                             # Excludes .env, .vscode/, data/raw/, and cache files
├── README.md                              # Project documentation & key business findings
└── requirements.txt                       # Python dependencies (pandas, SQLAlchemy, pymysql)
```