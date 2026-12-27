/*
  Analytics 06 | SQL Server / SSMS | Customer and product reporting
  Install after ddl_gold.sql. Run the whole file. No warehouse rows are changed.
  CREATE OR ALTER replaces definitions of the two named views if they exist.
  Read both views between refreshes. They summarize all observed history.
  Customer and product totals use different inclusion rules (see below).
*/
USE DataWarehouse;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- One row per buyer with at least one eligible order, as in 04_customer_rfm.sql.
-- Reject a whole order if any line lacks a customer, date or positive amount,
-- or if the same order number maps to multiple dates or customers.
CREATE OR ALTER VIEW gold.report_customers AS
WITH eligible AS (
    SELECT NULLIF(TRIM(order_number), '') AS order_id,
           MIN(customer_key) AS customer_key, MIN(order_date) AS order_date,
           SUM(CAST(sales_amount AS BIGINT)) AS order_total
    FROM gold.fact_sales
    WHERE NULLIF(TRIM(order_number), '') IS NOT NULL
    GROUP BY NULLIF(TRIM(order_number), '')
    HAVING COUNT_BIG(customer_key) = COUNT_BIG(*) AND MIN(customer_key) = MAX(customer_key)
       AND COUNT_BIG(order_date) = COUNT_BIG(*) AND MIN(order_date) = MAX(order_date)
       AND COUNT_BIG(sales_amount) = COUNT_BIG(*) AND MIN(sales_amount) > 0
), totals AS (
    SELECT customer_key, MIN(order_date) AS first_purchase, MAX(order_date) AS last_purchase,
           COUNT_BIG(*) AS frequency_orders, SUM(order_total) AS monetary_value
    FROM eligible GROUP BY customer_key
), buyers AS (
    SELECT t.*, MAX(last_purchase) OVER () AS reference_date,
           DATEDIFF(DAY, last_purchase, MAX(last_purchase) OVER ()) AS recency_days
    FROM totals t
), positions AS (
    -- Midpoint ranks ensure tied values get the same score.
    SELECT b.*, COUNT_BIG(*) OVER () AS n,
           RANK() OVER (ORDER BY recency_days DESC) AS r_pos,
           RANK() OVER (ORDER BY frequency_orders) AS f_pos,
           RANK() OVER (ORDER BY monetary_value) AS m_pos,
           COUNT_BIG(*) OVER (PARTITION BY recency_days) AS r_ties,
           COUNT_BIG(*) OVER (PARTITION BY frequency_orders) AS f_ties,
           COUNT_BIG(*) OVER (PARTITION BY monetary_value) AS m_ties
    FROM buyers b
), scores AS (
    SELECT customer_key, reference_date, first_purchase, last_purchase, recency_days,
           frequency_orders, monetary_value,
           CAST(1.0 * monetary_value / frequency_orders AS DECIMAL(24,2)) AS avg_order_value,
           1 + CAST(FLOOR(5.0 * (r_pos - 1 + r_ties / 2.0) / n) AS INT) AS r_score,
           1 + CAST(FLOOR(5.0 * (f_pos - 1 + f_ties / 2.0) / n) AS INT) AS f_score,
           1 + CAST(FLOOR(5.0 * (m_pos - 1 + m_ties / 2.0) / n) AS INT) AS m_score
    FROM positions
)
SELECT s.*, CONCAT(r_score, f_score, m_score) AS rfm_code,
       CASE
           WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4
                AND frequency_orders >= 2 THEN 'Champions'
           WHEN r_score <= 2 AND (m_score >= 4 OR frequency_orders >= 2) THEN 'At risk'
           WHEN r_score <= 2 THEN 'Inactive one-order buyers'
           WHEN frequency_orders = 1 AND r_score >= 4 THEN 'Recent first-time buyers'
           WHEN frequency_orders >= 2 AND f_score >= 4 THEN 'Loyal buyers'
           WHEN m_score >= 4 THEN 'High spenders'
           ELSE 'Other active buyers'
       END AS segment
FROM scores s;
GO

-- One row per category ID + product number sold. Each line uses the cost from
-- its matched product version. Labels come from the latest sold version.
-- The NULL/NULL group keeps unassigned revenue in reconciliation totals.
-- Costs are assumed to be per unit and in the same currency as sales.
CREATE OR ALTER VIEW gold.report_products AS
WITH versions AS (
    SELECT p.*, COUNT_BIG(*) OVER (PARTITION BY product_key) AS key_count
    FROM gold.dim_products p
), lines AS (
    SELECT f.order_date, NULLIF(TRIM(f.order_number), '') AS order_id, f.customer_key,
           f.sales_amount, f.quantity, v.product_key, v.category_id, v.product_number,
           v.product_name, v.category, v.subcategory, v.start_date,
           CASE WHEN v.cost >= 0 AND f.quantity > 0 AND f.sales_amount IS NOT NULL
                THEN CAST(v.cost AS BIGINT) * f.quantity END AS line_cost
    FROM gold.fact_sales f
    LEFT JOIN versions v ON v.product_key = f.product_key AND v.key_count = 1
        AND NULLIF(TRIM(v.category_id), '') IS NOT NULL
        AND NULLIF(TRIM(v.product_number), '') IS NOT NULL
), labeled AS (
    SELECT l.*, ROW_NUMBER() OVER (
        PARTITION BY category_id, product_number ORDER BY start_date DESC, product_key DESC
    ) AS label_rank
    FROM lines l
), totals AS (
    SELECT category_id, product_number,
           MAX(CASE WHEN label_rank = 1 THEN product_name END) AS product_name,
           MAX(CASE WHEN label_rank = 1 THEN category END) AS category,
           MAX(CASE WHEN label_rank = 1 THEN subcategory END) AS subcategory,
           COUNT_BIG(DISTINCT product_key) AS versions_sold,
           MIN(order_date) AS first_sale, MAX(order_date) AS last_sale,
           COUNT_BIG(*) AS sales_lines, COUNT_BIG(DISTINCT order_id) AS orders,
           COUNT_BIG(DISTINCT customer_key) AS matched_buyers,
           SUM(CAST(quantity AS BIGINT)) AS known_units,
           SUM(CAST(sales_amount AS BIGINT)) AS known_revenue,
           COUNT_BIG(*) - COUNT_BIG(sales_amount) AS missing_amount_lines,
           COUNT_BIG(*) - COUNT_BIG(line_cost) AS uncosted_lines,
           SUM(CASE WHEN line_cost IS NOT NULL THEN CAST(sales_amount AS BIGINT) END)
               AS costed_revenue,
           SUM(CAST(line_cost AS DECIMAL(28,0))) AS known_cost
    FROM labeled GROUP BY category_id, product_number
), performance AS (
    SELECT t.*,
           CASE WHEN uncosted_lines = 0 THEN known_revenue - known_cost END AS gross_profit,
           CASE WHEN product_number IS NOT NULL AND known_revenue IS NOT NULL
                THEN DENSE_RANK() OVER (
                    PARTITION BY category_id ORDER BY known_revenue DESC
                ) END AS category_revenue_rank
    FROM totals t
)
SELECT p.*,
       CASE WHEN product_number IS NULL THEN 'UNASSIGNED' ELSE 'IDENTIFIED' END AS product_status,
       CAST(100.0 * gross_profit / NULLIF(known_revenue, 0) AS DECIMAL(28,2)) AS gross_margin_pct,
       CAST(100.0 * known_revenue / NULLIF(SUM(known_revenue) OVER (), 0)
            AS DECIMAL(28,2)) AS revenue_share_pct
FROM performance p;
GO
