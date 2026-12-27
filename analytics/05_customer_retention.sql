/*
  Analytics 05 | Monthly retention and acquisition cohorts | SQL Server 2017+
  Run the entire script in SSMS between warehouse refreshes.
  Reads gold.fact_sales. Writes only local temporary tables.
  Uses the same order eligibility rules as 04_customer_rfm.sql.
  First purchase means first eligible purchase visible in this extract.
  A month with no eligible orders anywhere has unknown coverage, not 0% retention.
  First and last observed months may be partial. Inspect dates before reporting.
  Percent columns use a 0 to 100 scale. No customer identifiers are returned.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
DROP TABLE IF EXISTS #ret_lines, #ret_orders, #ret_buyers, #ret_activity,
                     #ret_months, #ret_cells;

SELECT NULLIF(TRIM(order_number), '') AS order_id, customer_key, order_date,
       CAST(sales_amount AS BIGINT) AS amount
INTO #ret_lines
FROM gold.fact_sales;

-- One row per identified order. Each order has one primary exclusion reason.
SELECT order_id, MIN(customer_key) AS customer_key, MIN(order_date) AS order_date,
       COUNT_BIG(*) AS line_count, SUM(amount) AS known_sales,
       CASE
           WHEN COUNT_BIG(customer_key) <> COUNT_BIG(*) THEN 'Missing customer'
           WHEN MIN(customer_key) <> MAX(customer_key) THEN 'Conflicting customers'
           WHEN COUNT_BIG(order_date) <> COUNT_BIG(*) THEN 'Missing date'
           WHEN MIN(order_date) <> MAX(order_date) THEN 'Conflicting dates'
           WHEN COUNT_BIG(amount) <> COUNT_BIG(*) THEN 'Missing amount'
           WHEN MIN(amount) <= 0 THEN 'Nonpositive amount'
           ELSE 'Eligible'
       END AS eligibility
INTO #ret_orders
FROM #ret_lines
WHERE order_id IS NOT NULL
GROUP BY order_id;

-- 1. Coverage. Known sales include all non-NULL amounts even in rejected orders.
-- Unidentified lines have no reliable order count.
SELECT eligibility, COUNT_BIG(*) AS orders, SUM(line_count) AS sales_lines,
       SUM(known_sales) AS known_sales
FROM #ret_orders GROUP BY eligibility
UNION ALL
SELECT 'Missing order number', CAST(NULL AS BIGINT), COUNT_BIG(*), SUM(amount)
FROM #ret_lines WHERE order_id IS NULL;

DECLARE @as_of DATE;
SELECT @as_of = MAX(order_date) FROM #ret_orders WHERE eligibility = 'Eligible';
IF @as_of IS NULL
    THROW 51801, 'No eligible orders. Inspect the coverage grid.', 1;

-- Buyer totals for repeat purchase and inactivity.
SELECT customer_key, MIN(order_date) AS first_purchase, MAX(order_date) AS last_purchase,
       DATEDIFF(DAY, MAX(order_date), @as_of) AS recency_days,
       COUNT_BIG(*) AS frequency_orders, SUM(known_sales) AS monetary_value
INTO #ret_buyers
FROM #ret_orders WHERE eligibility = 'Eligible'
GROUP BY customer_key;


-- 2. Repeat purchases include multiple orders in the same month.
SELECT MIN(first_purchase) AS first_date, @as_of AS through_date,
       COUNT_BIG(*) AS buyers, SUM(frequency_orders) AS orders,
       SUM(monetary_value) AS eligible_revenue,
       COUNT_BIG(CASE WHEN frequency_orders > 1 THEN 1 END) AS repeat_buyers,
       CAST(100.0 * COUNT_BIG(CASE WHEN frequency_orders > 1 THEN 1 END)
            / COUNT_BIG(*) AS DECIMAL(6,2)) AS repeat_buyer_pct
FROM #ret_buyers;

-- Collapse multiple orders to one buyer/month BEFORE measuring returns.
;WITH monthly AS (
    SELECT customer_key, DATEFROMPARTS(YEAR(order_date), MONTH(order_date), 1) AS m,
           COUNT_BIG(*) AS orders, SUM(known_sales) AS revenue
    FROM #ret_orders WHERE eligibility = 'Eligible'
    GROUP BY customer_key, DATEFROMPARTS(YEAR(order_date), MONTH(order_date), 1)
)
SELECT customer_key, m, orders, revenue,
       MIN(m) OVER (PARTITION BY customer_key) AS cohort_month,
       LAG(m) OVER (PARTITION BY customer_key ORDER BY m) AS prev_active
INTO #ret_activity FROM monthly;

DECLARE @first DATE, @last DATE;
SELECT @first = MIN(m), @last = MAX(m) FROM #ret_activity;
;WITH calendar AS (
    SELECT @first AS m
    UNION ALL
    SELECT DATEADD(MONTH, 1, m) FROM calendar WHERE m < @last
), counts_by_month AS (
    SELECT m, COUNT_BIG(*) AS active_buyers,
           COUNT_BIG(CASE WHEN prev_active IS NULL THEN 1 END) AS first_buyers,
           COUNT_BIG(CASE WHEN DATEDIFF(MONTH, prev_active, m) = 1 THEN 1 END) AS retained,
           COUNT_BIG(CASE WHEN DATEDIFF(MONTH, prev_active, m) > 1 THEN 1 END) AS returned,
           SUM(orders) AS orders, SUM(revenue) AS revenue
    FROM #ret_activity GROUP BY m
)
SELECT c.m, b.active_buyers, b.first_buyers, b.retained, b.returned, b.orders, b.revenue,
       CASE WHEN b.m IS NULL THEN 'NO ELIGIBLE DATA'
            WHEN c.m IN (@first, @last) THEN 'CHECK BOUNDARY'
            ELSE 'OBSERVED' END AS coverage
INTO #ret_months
FROM calendar c LEFT JOIN counts_by_month b ON c.m = b.m
OPTION (MAXRECURSION 0);

-- 3. Previous-month buyers are the denominator. A lapse is not permanent churn.
-- After a gap, the split between retained and reactivated is unavailable.
;WITH history AS (
    SELECT *, LAG(active_buyers) OVER (ORDER BY m) AS prior_buyers,
           LAG(coverage) OVER (ORDER BY m) AS prior_coverage
    FROM #ret_months
)
SELECT m AS sales_month, coverage, prior_coverage, orders, revenue, active_buyers,
       first_buyers, prior_buyers,
       CASE WHEN prior_buyers IS NOT NULL THEN retained END AS retained_buyers,
       CASE WHEN prior_buyers IS NOT NULL THEN returned END AS reactivated_buyers,
       prior_buyers - retained AS lapsed_buyers,
       CAST(100.0 * retained / NULLIF(prior_buyers, 0) AS DECIMAL(6,2)) AS retention_pct
FROM history ORDER BY m;

-- One row per cohort and elapsed calendar month through the observation end.
-- 0 means no one returned in an observed month. NULL means no usable evidence.
;WITH cohort_activity AS (
    SELECT cohort_month, m, COUNT_BIG(*) AS buyers
    FROM #ret_activity GROUP BY cohort_month, m
)
SELECT a.m AS cohort_month, b.m AS activity_month,
       DATEDIFF(MONTH, a.m, b.m) AS month_index,
       a.coverage AS cohort_coverage, b.coverage AS activity_coverage,
       a.first_buyers AS cohort_size,
       CASE WHEN b.active_buyers IS NOT NULL THEN COALESCE(x.buyers, 0) END AS buyers
INTO #ret_cells
FROM #ret_months a JOIN #ret_months b ON b.m >= a.m
LEFT JOIN cohort_activity x ON x.cohort_month = a.m AND x.m = b.m
WHERE a.first_buyers > 0;

-- 4. Long format. Use this grid for a Power BI cohort matrix.
SELECT *, CAST(100.0 * buyers / cohort_size AS DECIMAL(6,2)) AS retention_pct
FROM #ret_cells ORDER BY cohort_month, month_index;

-- 5. Milestones. A buyer may skip month 1 and return in month 3.
-- Future milestones and no-data months remain NULL. Check grid 4 for coverage.
SELECT cohort_month, cohort_size,
       CAST(100.0 * MAX(CASE WHEN month_index = 0 THEN buyers END)
            / cohort_size AS DECIMAL(6,2)) AS m0_pct,
       CAST(100.0 * MAX(CASE WHEN month_index = 1 THEN buyers END)
            / cohort_size AS DECIMAL(6,2)) AS m1_pct,
       CAST(100.0 * MAX(CASE WHEN month_index = 2 THEN buyers END)
            / cohort_size AS DECIMAL(6,2)) AS m2_pct,
       CAST(100.0 * MAX(CASE WHEN month_index = 3 THEN buyers END)
            / cohort_size AS DECIMAL(6,2)) AS m3_pct,
       CAST(100.0 * MAX(CASE WHEN month_index = 6 THEN buyers END)
            / cohort_size AS DECIMAL(6,2)) AS m6_pct,
       CAST(100.0 * MAX(CASE WHEN month_index = 12 THEN buyers END)
            / cohort_size AS DECIMAL(6,2)) AS m12_pct
FROM #ret_cells GROUP BY cohort_month, cohort_size ORDER BY cohort_month;

-- 6. Days since last eligible purchase. Illustrative cutoffs, not a churn model.
;WITH buckets AS (
    SELECT CASE WHEN recency_days <= 30 THEN '01 | 0-30'
                WHEN recency_days <= 60 THEN '02 | 31-60'
                WHEN recency_days <= 90 THEN '03 | 61-90'
                ELSE '04 | 91+' END AS days_inactive,
           monetary_value
    FROM #ret_buyers
)
SELECT days_inactive, COUNT_BIG(*) AS buyers,
       CAST(100.0 * COUNT_BIG(*) / SUM(COUNT_BIG(*)) OVER () AS DECIMAL(6,2)) AS buyer_pct,
       SUM(monetary_value) AS historical_sales
FROM buckets GROUP BY days_inactive ORDER BY days_inactive;

-- 7. Reconcile totals and the cohort matrix. PASS does not certify source completeness.
SELECT CASE WHEN (SELECT COUNT_BIG(*) FROM #ret_buyers) = (SELECT SUM(first_buyers) FROM #ret_months)
             AND (SELECT SUM(frequency_orders) FROM #ret_buyers) = (SELECT SUM(orders) FROM #ret_months)
             AND (SELECT SUM(monetary_value) FROM #ret_buyers) = (SELECT SUM(revenue) FROM #ret_months)
             AND NOT EXISTS (SELECT 1 FROM #ret_cells
                             WHERE buyers > cohort_size OR (month_index = 0 AND buyers <> cohort_size))
             AND NOT EXISTS (SELECT 1 FROM #ret_months
                             WHERE active_buyers <> first_buyers + retained + returned)
             AND NOT EXISTS (SELECT 1 FROM #ret_months m
                             WHERE m.active_buyers <> COALESCE(
                                 (SELECT SUM(c.buyers) FROM #ret_cells c WHERE c.activity_month = m.m), 0))
            THEN 'PASS' ELSE 'REVIEW' END AS reconciliation,
       COUNT_BIG(CASE WHEN active_buyers IS NULL THEN 1 END) AS months_without_eligible_data
FROM #ret_months;

DROP TABLE #ret_cells, #ret_months, #ret_activity, #ret_buyers, #ret_orders, #ret_lines;
GO
