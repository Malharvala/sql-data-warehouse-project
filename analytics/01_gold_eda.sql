/*
  Sales warehouse | Gold exploration 01-06 | SQL Server 2017+ / SSMS
  Run the entire file between refreshes after quality_checks_gold.sql.
  The only objects created or removed are session-local temporary tables.
  Read the numbered grids in order. Amounts use source currency units.
  Ranking is by known gross sales, not profit. Keep missing values visible.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
DECLARE @top_n INT = 10;

-- 01 | Database exploration. Expect 9, 12 and 13 columns respectively.
SELECT TABLE_NAME AS view_name, ORDINAL_POSITION AS position_in_view,
       COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'gold'
  AND TABLE_NAME IN ('dim_customers','dim_products','fact_sales')
ORDER BY TABLE_NAME, ORDINAL_POSITION;

-- Read each view once. Never join a sale to every historical product version.
DROP TABLE IF EXISTS #eda_c, #eda_p, #eda_f;
SELECT customer_key, country INTO #eda_c FROM gold.dim_customers;
SELECT product_key, product_number, category_id, category, subcategory,
       is_open_ended INTO #eda_p FROM gold.dim_products;

IF EXISTS (SELECT customer_key FROM #eda_c GROUP BY customer_key
           HAVING customer_key IS NULL OR COUNT_BIG(*) > 1)
    THROW 51401, 'Inspect customer keys before aggregating sales.', 1;
IF EXISTS (SELECT product_key FROM #eda_p GROUP BY product_key
           HAVING product_key IS NULL OR COUNT_BIG(*) > 1)
    THROW 51402, 'Inspect product version keys before aggregating sales.', 1;

SELECT NULLIF(TRIM(f.order_number), '') AS order_number,
       f.customer_key, f.product_key, f.order_date, f.shipping_date, f.due_date,
       CAST(f.sales_amount AS BIGINT) AS amount, CAST(f.quantity AS BIGINT) AS units,
       f.customer_status, f.product_status, p.category_id, p.product_number,
       COALESCE(p.category, N'Unassigned') AS category,
       COALESCE(c.country, N'Unassigned') AS country
INTO #eda_f
FROM gold.fact_sales AS f
LEFT JOIN #eda_c AS c ON c.customer_key = f.customer_key
LEFT JOIN #eda_p AS p ON p.product_key = f.product_key;

IF NOT EXISTS (SELECT 1 FROM #eda_f)
    THROW 51403, 'No sales lines. Check the Silver load and Gold views.', 1;

-- 02 | Dimension exploration. These counts include customers with no sales.
SELECT COALESCE(country, N'Unassigned') AS country, COUNT_BIG(*) AS registered_customers
FROM #eda_c GROUP BY COALESCE(country, N'Unassigned')
ORDER BY registered_customers DESC, country;

-- A product version is one row. A category ID + product number defines a product here.
WITH products AS (
    SELECT category, subcategory, category_id, product_number,
           COUNT_BIG(*) AS versions, MAX(is_open_ended) AS has_open_version
    FROM #eda_p GROUP BY category, subcategory, category_id, product_number
)
SELECT category, subcategory, COUNT_BIG(*) AS product_groups,
       SUM(versions) AS product_versions,
       SUM(CAST(has_open_version AS BIGINT)) AS groups_with_open_version
FROM products GROUP BY category, subcategory
ORDER BY product_groups DESC, category, subcategory;

-- 03 | Date exploration. Months with orders exclude months with no sales.
SELECT MIN(order_date) AS first_order, MAX(order_date) AS last_order,
       DATEDIFF(DAY, MIN(order_date), MAX(order_date)) AS elapsed_days,
       COUNT_BIG(DISTINCT YEAR(order_date) * 100 + MONTH(order_date)) AS active_months,
       COUNT_BIG(*) - COUNT_BIG(order_date) AS undated_lines,
       COUNT_BIG(CASE WHEN shipping_date < order_date THEN 1 END) AS shipped_before_order,
       COUNT_BIG(CASE WHEN shipping_date > due_date THEN 1 END) AS shipped_after_due_date
FROM #eda_f;

-- 04 | Measures. Order count excludes missing and blank order numbers.
SELECT COUNT_BIG(*) AS sales_lines, COUNT_BIG(DISTINCT order_number) AS orders,
       COUNT_BIG(DISTINCT customer_key) AS matched_buyers,
       SUM(units) AS known_units, SUM(amount) AS known_revenue,
       COUNT_BIG(*) - COUNT_BIG(amount) AS missing_amount_lines,
       COUNT_BIG(*) - COUNT_BIG(units) AS missing_quantity_lines,
       COUNT_BIG(*) - COUNT_BIG(order_number) AS missing_order_lines
FROM #eda_f;

-- Average order value (AOV) uses only identified orders with every amount present.
-- An incomplete order is excluded in full, even if some of its lines have prices.
WITH orders AS (
    SELECT order_number, SUM(amount) AS order_total,
           COUNT_BIG(*) - COUNT_BIG(amount) AS missing_lines
    FROM #eda_f WHERE order_number IS NOT NULL GROUP BY order_number
)
SELECT COUNT_BIG(CASE WHEN missing_lines = 0 THEN 1 END) AS complete_orders,
       COUNT_BIG(CASE WHEN missing_lines > 0 THEN 1 END) AS incomplete_orders,
       CAST(AVG(CASE WHEN missing_lines = 0 THEN CAST(order_total AS DECIMAL(28,4)) END)
            AS DECIMAL(28,2)) AS complete_order_aov
FROM orders;

-- How much revenue is attached to unresolved relationships?
SELECT customer_status, product_status, COUNT_BIG(*) AS sales_lines,
       SUM(amount) AS known_revenue
FROM #eda_f GROUP BY customer_status, product_status
ORDER BY sales_lines DESC, customer_status, product_status;

-- 05 | Magnitude. Each breakdown should reconcile separately to known revenue.
-- An order can span multiple categories. Do not add category order counts.
SELECT category, COUNT_BIG(DISTINCT order_number) AS orders, SUM(units) AS units,
       SUM(amount) AS known_revenue, COUNT_BIG(*) - COUNT_BIG(amount) AS missing_amount_lines
FROM #eda_f GROUP BY category ORDER BY known_revenue DESC, category;

SELECT country, COUNT_BIG(DISTINCT customer_key) AS matched_buyers,
       COUNT_BIG(DISTINCT order_number) AS orders, SUM(amount) AS known_revenue
FROM #eda_f GROUP BY country ORDER BY known_revenue DESC, country;

-- 06 | Ranking. Include ties at the cutoff. Rank matched keys with known revenue.
WITH customer_totals AS (
    SELECT customer_key, COUNT_BIG(DISTINCT order_number) AS orders,
           SUM(amount) AS known_revenue, COUNT_BIG(*) - COUNT_BIG(amount) AS missing_lines
    FROM #eda_f WHERE customer_key IS NOT NULL
    GROUP BY customer_key HAVING COUNT_BIG(amount) > 0
), ranked AS (
    SELECT *, DENSE_RANK() OVER (ORDER BY known_revenue DESC) AS revenue_rank
    FROM customer_totals
)
SELECT * FROM ranked WHERE revenue_rank <= @top_n
ORDER BY revenue_rank, customer_key;

-- Combine historical versions only after matching each line to one version.
WITH product_totals AS (
    SELECT category_id, product_number, SUM(units) AS units, SUM(amount) AS known_revenue,
           COUNT_BIG(DISTINCT product_key) AS versions_sold,
           COUNT_BIG(*) - COUNT_BIG(amount) AS missing_lines
    FROM #eda_f
    WHERE product_key IS NOT NULL AND product_number IS NOT NULL AND category_id IS NOT NULL
    GROUP BY category_id, product_number HAVING COUNT_BIG(amount) > 0
), ranked AS (
    SELECT *, DENSE_RANK() OVER (ORDER BY known_revenue DESC) AS revenue_rank
    FROM product_totals
)
SELECT * FROM ranked WHERE revenue_rank <= @top_n
ORDER BY revenue_rank, category_id, product_number;

DROP TABLE #eda_f, #eda_p, #eda_c;
GO
