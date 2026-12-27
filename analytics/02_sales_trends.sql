/*
  DataWarehouse | Gold analytics 02 | SQL Server 2017+ / SSMS
  Run the full file. Reads gold.fact_sales once. Only session-local temp tables change.
  1. Date and amount coverage   2. Monthly growth   3. Running totals and averages
  4. Annual growth             5. Same months across adjacent years

  Known revenue sums non-null line amounts. Undated sales stay in grid 1 only.
  Calendar gaps stay NULL because the extract cannot establish zero activity.
  A month with any missing amount is excluded from growth and moving averages.
  Edge periods may be partial. Verify extraction dates before interpreting rates.
  A zero denominator produces NULL. Percentages are displayed as 12.50 for 12.5%.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
DROP TABLE IF EXISTS #trend_lines, #trend_months, #trend_years;

SELECT order_date, NULLIF(TRIM(order_number), '') AS order_number,
       CAST(sales_amount AS BIGINT) AS amount, CAST(quantity AS BIGINT) AS units
INTO #trend_lines
FROM gold.fact_sales;

-- 1. Compare all_known_revenue with the EDA total, then separate undated revenue.
SELECT MIN(order_date) AS first_order_date, MAX(order_date) AS last_order_date,
       COUNT_BIG(*) AS sales_lines, SUM(amount) AS all_known_revenue,
       COUNT_BIG(*) - COUNT_BIG(order_date) AS undated_lines,
       SUM(CASE WHEN order_date IS NULL THEN amount ELSE 0 END) AS undated_known_revenue,
       SUM(CASE WHEN order_date IS NOT NULL THEN amount ELSE 0 END) AS dated_known_revenue,
       COUNT_BIG(*) - COUNT_BIG(amount) AS missing_amount_lines
FROM #trend_lines;

IF NOT EXISTS (SELECT 1 FROM #trend_lines WHERE order_date IS NOT NULL)
    THROW 51601, 'No dated sales. Check the Gold load and Silver date conversion.', 1;

DECLARE @first DATE, @last DATE;
SELECT @first = DATEFROMPARTS(YEAR(MIN(order_date)), MONTH(MIN(order_date)), 1),
       @last  = DATEFROMPARTS(YEAR(MAX(order_date)), MONTH(MAX(order_date)), 1)
FROM #trend_lines;

-- A continuous calendar makes LAG(..., 12) refer to exactly one year earlier.
;WITH calendar AS (
    SELECT @first AS month_start
    UNION ALL
    SELECT DATEADD(MONTH, 1, month_start)
    FROM calendar WHERE month_start < @last
), totals AS (
    SELECT DATEFROMPARTS(YEAR(order_date), MONTH(order_date), 1) AS month_start,
           COUNT_BIG(*) AS line_count, COUNT_BIG(DISTINCT order_number) AS orders,
           SUM(amount) AS known_revenue, SUM(units) AS known_units,
           COUNT_BIG(*) - COUNT_BIG(amount) AS missing_amounts
    FROM #trend_lines WHERE order_date IS NOT NULL
    GROUP BY DATEFROMPARTS(YEAR(order_date), MONTH(order_date), 1)
)
SELECT c.month_start, t.line_count, t.orders, t.known_units, t.known_revenue,
       t.missing_amounts,
       CASE WHEN t.missing_amounts = 0 THEN t.known_revenue END AS revenue,
       CASE WHEN t.line_count IS NULL THEN 'GAP'
            WHEN t.missing_amounts > 0 THEN 'MISSING_AMOUNT'
            WHEN c.month_start IN (@first, @last) THEN 'CHECK_BOUNDARY'
            ELSE 'OBSERVED' END AS coverage
INTO #trend_months
FROM calendar c LEFT JOIN totals t ON t.month_start = c.month_start
OPTION (MAXRECURSION 0);

-- 2. Compare each month with its predecessor and the same month last year.
-- Boundary comparisons are provisional. Inspect the three coverage columns.
;WITH comparisons AS (
    SELECT m.*,
           LAG(revenue) OVER (ORDER BY month_start) AS prior_month,
           LAG(revenue, 12) OVER (ORDER BY month_start) AS prior_year_month,
           LAG(coverage) OVER (ORDER BY month_start) AS prior_month_status,
           LAG(coverage, 12) OVER (ORDER BY month_start) AS prior_year_status
    FROM #trend_months m
)
SELECT month_start, coverage, orders, known_units, known_revenue, missing_amounts,
       revenue, prior_month, prior_month_status,
       CAST(100.0 * (revenue - prior_month) / NULLIF(prior_month, 0)
            AS DECIMAL(28,2)) AS mom_pct,
       prior_year_month, prior_year_status,
       CAST(100.0 * (revenue - prior_year_month) / NULLIF(prior_year_month, 0)
            AS DECIMAL(28,2)) AS yoy_month_pct
FROM comparisons ORDER BY month_start;

-- 3. Running totals retain known amounts, including those in incomplete months.
-- A trailing mean requires all three calendar months with no missing amounts.
SELECT month_start, coverage, known_revenue,
       SUM(known_revenue) OVER (
           ORDER BY month_start ROWS UNBOUNDED PRECEDING) AS running_known_revenue,
       SUM(known_revenue) OVER (
           PARTITION BY YEAR(month_start) ORDER BY month_start
           ROWS UNBOUNDED PRECEDING) AS ytd_known_revenue,
       CASE WHEN COUNT(revenue) OVER (
           ORDER BY month_start ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) = 3
           THEN CAST(AVG(CAST(revenue AS DECIMAL(28,4))) OVER (
           ORDER BY month_start ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)
           AS DECIMAL(28,2)) END AS trailing_3m_avg,
       COUNT(CASE WHEN coverage = 'CHECK_BOUNDARY' THEN 1 END) OVER (
           ORDER BY month_start ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS boundary_months_in_window
FROM #trend_months ORDER BY month_start;

-- 4. Suppress full-year rates unless BOTH years have 12 usable months.
-- First and last months of the dataset still require a coverage check.
SELECT YEAR(month_start) AS sales_year, COUNT(revenue) AS usable_months,
       SUM(known_revenue) AS known_revenue,
       CASE WHEN COUNT(revenue) = 12 THEN SUM(revenue) END AS annual_revenue,
       MAX(CASE WHEN month_start IN (@first, @last) THEN 1 ELSE 0 END) AS touches_boundary
INTO #trend_years
FROM #trend_months GROUP BY YEAR(month_start);

;WITH annual AS (
    SELECT y.*, LAG(annual_revenue) OVER (ORDER BY sales_year) AS prior_year,
           LAG(touches_boundary) OVER (ORDER BY sales_year) AS prior_boundary
    FROM #trend_years y
)
SELECT sales_year, usable_months, known_revenue, annual_revenue, prior_year,
       CAST(100.0 * (annual_revenue - prior_year) / NULLIF(prior_year, 0)
            AS DECIMAL(28,2)) AS yoy_pct,
       CASE WHEN annual_revenue IS NULL THEN 'INCOMPLETE YEAR'
            WHEN prior_year IS NULL THEN 'NO COMPARABLE YEAR'
            WHEN prior_year = 0 THEN 'ZERO BASE'
            WHEN touches_boundary = 1 OR prior_boundary = 1 THEN 'VERIFY BOUNDARIES'
            ELSE '12 MONTHS EACH' END AS comparison_note
FROM annual ORDER BY sales_year;

-- 5. Compare the same available months only. Exclude both outer months.
-- A partial-year pair may be nonconsecutive. Read included_months before reporting.
;WITH pairs AS (
    SELECT a.month_start, a.revenue AS current_amount, b.revenue AS prior_amount
    FROM #trend_months a JOIN #trend_months b
      ON DATEDIFF(MONTH, b.month_start, a.month_start) = 12
    WHERE a.coverage = 'OBSERVED' AND b.coverage = 'OBSERVED'
), matched AS (
    SELECT YEAR(month_start) AS sales_year, COUNT(*) AS month_pairs,
           STRING_AGG(CONVERT(VARCHAR(2), MONTH(month_start)), ',')
               WITHIN GROUP (ORDER BY month_start) AS included_months,
           SUM(current_amount) AS this_period, SUM(prior_amount) AS last_period
    FROM pairs GROUP BY YEAR(month_start)
)
SELECT sales_year, sales_year - 1 AS prior_year, month_pairs, included_months,
       this_period, last_period,
       CAST(100.0 * (this_period - last_period) / NULLIF(last_period, 0)
            AS DECIMAL(28,2)) AS matched_growth_pct
FROM matched ORDER BY sales_year;

DROP TABLE #trend_lines, #trend_months, #trend_years;
GO
