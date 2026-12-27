/*
  Analytics 03 | Product performance and revenue contribution
  Run the complete script in SSMS after the Gold checks, between refreshes.
  SQL Server 2017+. Only session-local temporary tables are changed.
  Grids 1-5: coverage, annual performance, category share, product share,
  and the observed share of products needed to reach 80% of eligible revenue.
  Amounts use the source currency. 12.50 in a pct column means 12.5%.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
DROP TABLE IF EXISTS #pp_dim, #pp_lines, #pp_rank;

-- Join by version key first. Group versions by category ID and product number later.
SELECT product_key, category_id, product_number, category
INTO #pp_dim FROM gold.dim_products;

IF EXISTS (SELECT product_key FROM #pp_dim GROUP BY product_key
           HAVING product_key IS NULL OR COUNT_BIG(*) > 1)
    THROW 51701, 'Check Gold product version keys before analyzing sales.', 1;

SELECT f.order_date, YEAR(f.order_date) AS sales_year,
       CAST(f.sales_amount AS BIGINT) AS amount, f.product_key,
       NULLIF(TRIM(p.category_id), '') AS category_id,
       NULLIF(TRIM(p.product_number), '') AS product_number,
       COALESCE(NULLIF(TRIM(p.category), ''), N'Unassigned') AS category
INTO #pp_lines
FROM gold.fact_sales AS f
LEFT JOIN #pp_dim AS p ON p.product_key = f.product_key;

IF NOT EXISTS (SELECT 1 FROM #pp_lines)
    THROW 51702, 'No sales lines. Check the Silver load and Gold views.', 1;

-- 1. Reconcile known revenue to the earlier EDA. Counts can overlap.
SELECT MIN(order_date) AS first_date, MAX(order_date) AS last_date,
       COUNT_BIG(*) AS sales_lines, SUM(amount) AS known_revenue,
       COUNT_BIG(*) - COUNT_BIG(amount) AS missing_amount_lines,
       COUNT_BIG(*) - COUNT_BIG(order_date) AS undated_lines,
       COUNT_BIG(CASE WHEN category_id IS NULL OR product_number IS NULL THEN 1 END)
           AS unidentified_product_lines,
       SUM(CASE WHEN category_id IS NULL OR product_number IS NULL THEN amount ELSE 0 END)
           AS unidentified_known_revenue
FROM #pp_lines;

-- 2. Compare with the actual previous calendar year and earlier eligible years.
-- A year needs 12 observed warehouse months. Check first/last extract dates
-- independently: observing a month does not prove every day was captured.
-- Use only years with sales for that product. Do not infer zero before launch.
;WITH coverage AS (
    SELECT sales_year, COUNT(DISTINCT MONTH(order_date)) AS months_seen
    FROM #pp_lines WHERE sales_year IS NOT NULL GROUP BY sales_year
), yearly AS (
    SELECT category_id, product_number, sales_year, SUM(amount) AS known_sales,
           COUNT_BIG(*) - COUNT_BIG(amount) AS missing_lines
    FROM #pp_lines
    WHERE sales_year IS NOT NULL AND category_id IS NOT NULL AND product_number IS NOT NULL
    GROUP BY category_id, product_number, sales_year
), eligible AS (
    SELECT y.*, c.months_seen,
           CASE WHEN c.months_seen = 12 AND y.missing_lines = 0
                THEN y.known_sales END AS comparable_sales
    FROM yearly AS y JOIN coverage AS c ON c.sales_year = y.sales_year
), history AS (
    SELECT e.*,
           AVG(CAST(comparable_sales AS DECIMAL(28,4))) OVER (
               PARTITION BY category_id, product_number ORDER BY sales_year
               ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prior_avg,
           COUNT(comparable_sales) OVER (
               PARTITION BY category_id, product_number ORDER BY sales_year
               ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prior_years
    FROM eligible AS e
)
SELECT h.category_id, h.product_number, h.sales_year, h.months_seen,
       h.known_sales, h.missing_lines, h.comparable_sales,
       h.prior_years, CAST(h.prior_avg AS DECIMAL(28,2)) AS prior_avg,
       CAST(h.comparable_sales - h.prior_avg AS DECIMAL(28,2)) AS vs_avg,
       CASE WHEN h.comparable_sales IS NULL THEN 'CHECK COVERAGE'
            WHEN h.prior_avg IS NULL THEN 'NO BASELINE'
            WHEN h.comparable_sales > h.prior_avg THEN 'ABOVE'
            WHEN h.comparable_sales < h.prior_avg THEN 'BELOW'
            ELSE 'EQUAL' END AS performance,
       p.comparable_sales AS previous_year_sales,
       h.comparable_sales - p.comparable_sales AS yoy_change,
       CAST(100.0 * (h.comparable_sales - p.comparable_sales)
            / NULLIF(p.comparable_sales, 0) AS DECIMAL(28,2)) AS yoy_pct
FROM history AS h LEFT JOIN eligible AS p
  ON p.category_id = h.category_id AND p.product_number = h.product_number
 AND p.sales_year = h.sales_year - 1
ORDER BY h.sales_year DESC, h.category_id, h.product_number;

-- 3. All-time category share includes undated and unassigned sales.
-- SUM ignores NULL amounts. Shares can differ from 100% by rounding.
;WITH categories AS (
    SELECT category, COUNT_BIG(*) AS sales_lines, SUM(amount) AS known_sales,
           COUNT_BIG(*) - COUNT_BIG(amount) AS missing_lines
    FROM #pp_lines GROUP BY category
)
SELECT category, sales_lines, missing_lines, known_sales,
       CAST(100.0 * known_sales / NULLIF(SUM(known_sales) OVER (), 0)
            AS DECIMAL(28,2)) AS share_of_known_revenue_pct
FROM categories ORDER BY known_sales DESC, category;

-- 4. Pareto base: identified products with positive known total revenue.
-- Keep missing_lines visible because totals for those products can be understated.
-- RANGE groups equal totals. Exclude the whole tie group from the prior subtotal.
;WITH products AS (
    SELECT category_id, product_number, SUM(amount) AS known_sales,
           COUNT_BIG(DISTINCT product_key) AS versions_sold,
           COUNT_BIG(*) - COUNT_BIG(amount) AS missing_lines
    FROM #pp_lines WHERE category_id IS NOT NULL AND product_number IS NOT NULL
    GROUP BY category_id, product_number HAVING SUM(amount) > 0
), distribution AS (
    SELECT p.*, DENSE_RANK() OVER (ORDER BY known_sales DESC) AS revenue_rank,
           SUM(known_sales) OVER () AS eligible_total,
           SUM(known_sales) OVER (ORDER BY known_sales DESC
               RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_sales,
           SUM(known_sales) OVER (PARTITION BY known_sales) AS tied_sales
    FROM products AS p
)
SELECT d.*,
       CASE WHEN (cumulative_sales - tied_sales) < 0.80 * eligible_total
            THEN 1 ELSE 0 END AS in_80pct_group
INTO #pp_rank FROM distribution AS d;

SELECT revenue_rank, category_id, product_number, versions_sold, missing_lines,
       known_sales,
       CAST(100.0 * known_sales / NULLIF(eligible_total, 0) AS DECIMAL(28,2)) AS share_pct,
       CAST(100.0 * cumulative_sales / NULLIF(eligible_total, 0)
            AS DECIMAL(28,2)) AS cumulative_pct,
       in_80pct_group
FROM #pp_rank ORDER BY revenue_rank, category_id, product_number;

-- 5. Test the 80/20 idea rather than assuming that exactly 20% will qualify.
-- No eligible products means zero counts and undefined shares.
SELECT COUNT_BIG(*) AS eligible_products,
       COUNT_BIG(CASE WHEN in_80pct_group = 1 THEN 1 END) AS products_to_80,
       CAST(100.0 * COUNT_BIG(CASE WHEN in_80pct_group = 1 THEN 1 END)
            / NULLIF(COUNT_BIG(*), 0) AS DECIMAL(28,2)) AS product_share_pct,
       SUM(known_sales) AS eligible_revenue,
       SUM(CASE WHEN in_80pct_group = 1 THEN known_sales ELSE 0 END) AS group_revenue,
       CAST(100.0 * SUM(CASE WHEN in_80pct_group = 1 THEN known_sales ELSE 0 END)
            / NULLIF(SUM(known_sales), 0) AS DECIMAL(28,2)) AS revenue_share_pct
FROM #pp_rank;

DROP TABLE #pp_dim, #pp_lines, #pp_rank;
GO
