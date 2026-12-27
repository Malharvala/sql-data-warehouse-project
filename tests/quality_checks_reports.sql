-- Run after analytics/06_reporting_views.sql, between warehouse refreshes.
USE DataWarehouse;
GO
-- 1. Expect PASS for both reports. An empty input needs review.
WITH order_summary AS (
    SELECT NULLIF(TRIM(order_number), '') AS order_id,
           COUNT(DISTINCT customer_key) AS buyers, COUNT(DISTINCT order_date) AS dates,
           MAX(CASE WHEN customer_key IS NULL OR order_date IS NULL
                     OR sales_amount IS NULL OR sales_amount <= 0 THEN 1 ELSE 0 END) AS invalid_line,
           SUM(CAST(sales_amount AS BIGINT)) AS revenue
    FROM gold.fact_sales
    GROUP BY NULLIF(TRIM(order_number), '')
), expected AS (
    SELECT COUNT_BIG(*) AS n, SUM(revenue) AS revenue FROM order_summary
    WHERE order_id IS NOT NULL AND buyers = 1 AND dates = 1 AND invalid_line = 0
), results AS (
    SELECT 'Eligible orders' AS scope_name, e.n AS expected_count, c.n AS report_count,
           e.revenue AS expected_sales, c.revenue AS report_sales
    FROM expected e CROSS JOIN (
        SELECT SUM(frequency_orders) AS n, SUM(monetary_value) AS revenue
        FROM gold.report_customers
    ) c
    UNION ALL
    SELECT 'All sales lines', f.n, p.n, f.revenue, p.revenue
    FROM (SELECT COUNT_BIG(*) AS n, SUM(CAST(sales_amount AS BIGINT)) AS revenue
          FROM gold.fact_sales) f
    CROSS JOIN (SELECT SUM(sales_lines) AS n, SUM(known_revenue) AS revenue
                FROM gold.report_products) p
)
SELECT *, CASE WHEN expected_count > 0 AND expected_count = report_count
                 AND expected_sales = report_sales THEN 'PASS' ELSE 'REVIEW' END AS result
FROM results;
GO
-- 2. Investigate returned rows before drawing profit conclusions.
SELECT category_id, product_number, product_status, known_revenue,
       missing_amount_lines, uncosted_lines, gross_profit
FROM gold.report_products
WHERE product_status = 'UNASSIGNED' OR uncosted_lines > 0
ORDER BY uncosted_lines DESC;
GO
-- 3. Segment overview. Weight average order value by orders.
SELECT segment, COUNT_BIG(*) AS buyers, SUM(frequency_orders) AS orders,
       SUM(monetary_value) AS revenue,
       CAST(1.0 * SUM(monetary_value) / NULLIF(SUM(frequency_orders),0)
            AS DECIMAL(24,2)) AS avg_order_value
FROM gold.report_customers
GROUP BY segment ORDER BY revenue DESC;
GO
-- 4. Top ten products with complete cost coverage.
SELECT TOP (10) category_id, product_number, product_name, known_revenue,
       gross_profit, gross_margin_pct
FROM gold.report_products
WHERE gross_profit IS NOT NULL
ORDER BY gross_profit DESC, category_id, product_number;
GO
