-- Run in SSMS after the Gold and reporting views, between refreshes.
-- Reads the warehouse and uses only a session-local temporary table.
USE DataWarehouse;
GO
SET NOCOUNT ON;
DROP TABLE IF EXISTS #product_match_review;
;WITH history AS (
    SELECT product_number, MIN(start_date) AS first_start
    FROM gold.dim_products
    GROUP BY product_number
), usable AS (
    SELECT product_key
    FROM gold.dim_products
    GROUP BY product_key
    HAVING COUNT_BIG(*) = 1
       AND MAX(NULLIF(TRIM(category_id), '')) IS NOT NULL
       AND MAX(NULLIF(TRIM(product_number), '')) IS NOT NULL
)
SELECT f.order_number, f.source_product_number, f.order_date, h.first_start,
       CAST(f.sales_amount AS BIGINT) AS amount,
       CASE WHEN f.order_date IS NULL THEN 'Missing or invalid date'
            WHEN f.product_status = 'AMBIGUOUS' THEN 'Overlapping versions'
            WHEN h.product_number IS NULL THEN 'Unknown product number'
            WHEN f.order_date < h.first_start THEN 'Before first version'
            WHEN f.product_key IS NULL THEN 'Outside validity windows'
            ELSE 'Duplicate key or missing identifiers' END AS reason
INTO #product_match_review
FROM gold.fact_sales f
LEFT JOIN history h ON h.product_number = f.source_product_number
LEFT JOIN usable u ON u.product_key = f.product_key
WHERE u.product_key IS NULL;

-- 1. Compare counts and known sales with the UNASSIGNED row in the product report.
WITH audit_totals AS (
    SELECT COUNT_BIG(*) AS n, SUM(amount) AS sales FROM #product_match_review
), report_totals AS (
    SELECT SUM(sales_lines) AS n, SUM(known_revenue) AS sales
    FROM gold.report_products WHERE product_status = 'UNASSIGNED'
)
SELECT a.n AS audit_lines, COALESCE(r.n,0) AS report_lines,
       a.sales AS audit_sales, r.sales AS report_sales,
       CASE WHEN a.n = COALESCE(r.n,0)
                 AND (a.sales = r.sales OR (a.sales IS NULL AND r.sales IS NULL))
            THEN 'PASS' ELSE 'REVIEW' END AS reconciliation
FROM audit_totals a CROSS JOIN report_totals r;

-- 2. Count each unassigned line once. Compare with the sample in the report.
SELECT reason, COUNT_BIG(*) AS sales_lines, SUM(amount) AS known_sales
FROM #product_match_review GROUP BY reason ORDER BY sales_lines DESC;

-- 3. Which product histories should be investigated first?
SELECT TOP (20) source_product_number, MIN(order_date) AS first_affected_sale,
       MAX(order_date) AS last_affected_sale, first_start,
       COUNT_BIG(*) AS affected_lines, SUM(amount) AS affected_sales
FROM #product_match_review WHERE reason = 'Before first version'
GROUP BY source_product_number, first_start
ORDER BY affected_sales DESC, source_product_number;

-- 4. Trace one example from the source extract.
SELECT TOP (10) order_number, source_product_number, order_date, first_start, amount, reason
FROM #product_match_review WHERE source_product_number = 'WB-H098'
ORDER BY order_date, order_number;
DROP TABLE #product_match_review;
GO
