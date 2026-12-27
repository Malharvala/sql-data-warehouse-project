/*
  Read-only warehouse checks. Run between refreshes, after ddl_gold.sql.
  The temporary snapshot is local to this SSMS session.
  Grid 1: checks. Grid 2: independent totals. Grid 3: match breakdown.
  Grid 4: up to 50 unresolved lines. Grid 5: revenue by category.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
DROP TABLE IF EXISTS #gold_lines;
SELECT * INTO #gold_lines FROM gold.fact_sales;

-- Compare the full multiset of source lines, including repeated identical rows.
;WITH signed_rows AS (
    SELECT sls_ord_num AS ord, sls_prd_key AS prod, sls_cust_id AS cust,
           sls_order_dt AS ordered, sls_ship_dt AS shipped, sls_due_dt AS due,
           sls_sales AS amount, sls_quantity AS qty, sls_price AS price,
           CAST(1 AS BIGINT) AS delta
    FROM silver.crm_sales_details
    UNION ALL
    SELECT order_number, source_product_number, source_customer_id,
           order_date, shipping_date, due_date, sales_amount, quantity, price, -1
    FROM #gold_lines
), differences AS (
    SELECT ord, prod, cust, ordered, shipped, due, amount, qty, price
    FROM signed_rows
    GROUP BY ord, prod, cust, ordered, shipped, due, amount, qty, price
    HAVING SUM(delta) <> 0
), checks AS (
    SELECT 'Empty Gold objects' AS check_name, COUNT_BIG(*) AS findings
    FROM (SELECT COUNT_BIG(*) AS n FROM gold.dim_customers
          UNION ALL SELECT COUNT_BIG(*) FROM gold.dim_products
          UNION ALL SELECT COUNT_BIG(*) FROM #gold_lines) AS x WHERE x.n = 0
    UNION ALL
    SELECT 'Null or duplicate customer keys', COUNT_BIG(*)
    FROM (SELECT customer_key FROM gold.dim_customers
          GROUP BY customer_key HAVING customer_key IS NULL OR COUNT_BIG(*) > 1) x
    UNION ALL
    SELECT 'Null or duplicate product version keys', COUNT_BIG(*)
    FROM (SELECT product_key FROM gold.dim_products
          GROUP BY product_key HAVING product_key IS NULL OR COUNT_BIG(*) > 1) x
    UNION ALL
    SELECT 'Product versions without a category', COUNT_BIG(*)
    FROM gold.dim_products WHERE category IS NULL
    UNION ALL
    SELECT 'Invalid product validity dates', COUNT_BIG(*) FROM gold.dim_products
    WHERE start_date IS NULL OR end_date < start_date
    UNION ALL
    SELECT 'Changed sales line groups', COUNT_BIG(*) FROM differences
    UNION ALL
    SELECT 'Unresolved customer lines', COUNT_BIG(*) FROM #gold_lines
    WHERE customer_key IS NULL OR customer_status <> 'MATCHED'
    UNION ALL
    SELECT 'Unresolved product lines', COUNT_BIG(*) FROM #gold_lines
    WHERE product_key IS NULL OR product_status <> 'MATCHED'
    UNION ALL
    SELECT 'Missing sales amounts', COUNT_BIG(*) FROM #gold_lines
    WHERE sales_amount IS NULL
    UNION ALL
    SELECT 'Invalid product assignments', COUNT_BIG(*) FROM #gold_lines f
    WHERE f.product_key IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM gold.dim_products p
        WHERE p.product_key = f.product_key AND p.product_number = f.source_product_number
          AND f.order_date >= p.start_date AND (p.end_date IS NULL OR f.order_date <= p.end_date))
    UNION ALL
    SELECT 'Invalid customer assignments', COUNT_BIG(*) FROM #gold_lines f
    WHERE f.customer_key IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM gold.dim_customers c
        WHERE c.customer_key = f.customer_key AND c.customer_key = f.source_customer_id)
)
SELECT check_name, findings, CASE WHEN findings = 0 THEN 'PASS' ELSE 'REVIEW' END AS result
FROM checks ORDER BY findings DESC, check_name;

SELECT 'Silver' AS layer, COUNT_BIG(*) AS sales_lines, COUNT_BIG(DISTINCT sls_ord_num) AS orders,
       SUM(CAST(sls_quantity AS BIGINT)) AS units, SUM(CAST(sls_sales AS BIGINT)) AS revenue,
       COUNT_BIG(*) - COUNT_BIG(sls_sales) AS missing_amounts
FROM silver.crm_sales_details
UNION ALL
SELECT 'Gold', COUNT_BIG(*), COUNT_BIG(DISTINCT order_number),
       SUM(CAST(quantity AS BIGINT)), SUM(CAST(sales_amount AS BIGINT)),
       COUNT_BIG(*) - COUNT_BIG(sales_amount)
FROM #gold_lines;

SELECT customer_status, product_status, COUNT_BIG(*) AS sales_lines,
       SUM(CAST(sales_amount AS BIGINT)) AS revenue
FROM #gold_lines GROUP BY customer_status, product_status;

SELECT TOP (50) order_number, source_product_number, source_customer_id, order_date,
       customer_status, product_status, sales_amount
FROM #gold_lines WHERE customer_status <> 'MATCHED' OR product_status <> 'MATCHED'
ORDER BY order_number, source_product_number;

-- Keep unresolved revenue visible. Suppress non-unique dimension keys.
SELECT COALESCE(p.category, N'Unassigned') AS category,
       COUNT_BIG(*) AS sales_lines, SUM(CAST(f.sales_amount AS BIGINT)) AS revenue
FROM #gold_lines f
LEFT JOIN (SELECT product_key, MAX(category) AS category FROM gold.dim_products
           GROUP BY product_key HAVING COUNT_BIG(*) = 1) p ON f.product_key = p.product_key
GROUP BY COALESCE(p.category, N'Unassigned') ORDER BY revenue DESC;
DROP TABLE #gold_lines;
GO
