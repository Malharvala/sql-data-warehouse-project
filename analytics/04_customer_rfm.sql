/*
  DataWarehouse | Analytics 04 | Customer segmentation and RFM
  SQL Server 2017+ / SSMS. Run the entire file between warehouse refreshes.
  Reads gold.fact_sales. Only session-local temporary tables change.

  Scope: observed purchase history through the latest eligible order date.
  Assumes order numbers identify a single customer and date across the extract.
  Exclude the entire order if any line fails validation. No product join is
  needed: an unresolved product does not invalidate a known customer purchase.
  No-purchase customers are outside this buyer-only analysis.
  Segments are relative business rules, not predictions of churn.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
DROP TABLE IF EXISTS #rf_lines, #rf_orders, #rf_buyers, #rf_scores;

SELECT NULLIF(TRIM(order_number), '') AS order_id, customer_key, order_date,
       CAST(sales_amount AS BIGINT) AS amount
INTO #rf_lines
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
INTO #rf_orders
FROM #rf_lines
WHERE order_id IS NOT NULL
GROUP BY order_id;

-- 1. Coverage. Known sales include all non-NULL amounts even in rejected orders.
-- Unidentified lines have no reliable order count.
SELECT eligibility, COUNT_BIG(*) AS orders, SUM(line_count) AS sales_lines,
       SUM(known_sales) AS known_sales
FROM #rf_orders GROUP BY eligibility
UNION ALL
SELECT 'Missing order number', CAST(NULL AS BIGINT), COUNT_BIG(*), SUM(amount)
FROM #rf_lines WHERE order_id IS NULL;

DECLARE @as_of DATE;
SELECT @as_of = MAX(order_date) FROM #rf_orders WHERE eligibility = 'Eligible';
IF @as_of IS NULL
    THROW 51801, 'No eligible orders. Inspect the coverage grid.', 1;

-- R: elapsed days, F: distinct orders, M: total sales in source currency.
SELECT customer_key, MIN(order_date) AS first_purchase, MAX(order_date) AS last_purchase,
       DATEDIFF(DAY, MAX(order_date), @as_of) AS recency_days,
       COUNT_BIG(*) AS frequency_orders, SUM(known_sales) AS monetary_value
INTO #rf_buyers
FROM #rf_orders WHERE eligibility = 'Eligible'
GROUP BY customer_key;

-- 2. Buyer profile. "One order" does not prove a customer is new.
SELECT @as_of AS reference_date, COUNT_BIG(*) AS buyers,
       COUNT_BIG(CASE WHEN frequency_orders = 1 THEN 1 END) AS one_order_buyers,
       COUNT_BIG(CASE WHEN frequency_orders > 1 THEN 1 END) AS repeat_buyers,
       CAST(100.0 * COUNT_BIG(CASE WHEN frequency_orders > 1 THEN 1 END)
            / NULLIF(COUNT_BIG(*), 0) AS DECIMAL(6,2)) AS repeat_buyer_pct,
       SUM(frequency_orders) AS eligible_orders, SUM(monetary_value) AS eligible_sales
FROM #rf_buyers;

-- Score from 1 (weak) to 5 (strong). Sort each metric from worst to best.
-- A tied group's midpoint = (buyers strictly below + half the tied buyers) / N.
-- NTILE(5) is for comparison only: it can split identical purchase counts.
;WITH positions AS (
    SELECT b.*, COUNT_BIG(*) OVER () AS n,
           RANK() OVER (ORDER BY recency_days DESC) AS r_pos,
           RANK() OVER (ORDER BY frequency_orders) AS f_pos,
           RANK() OVER (ORDER BY monetary_value) AS m_pos,
           COUNT_BIG(*) OVER (PARTITION BY recency_days) AS r_ties,
           COUNT_BIG(*) OVER (PARTITION BY frequency_orders) AS f_ties,
           COUNT_BIG(*) OVER (PARTITION BY monetary_value) AS m_ties,
           NTILE(5) OVER (ORDER BY frequency_orders, customer_key) AS ntile_demo
    FROM #rf_buyers AS b
), scores AS (
    SELECT customer_key, first_purchase, last_purchase, recency_days,
           frequency_orders, monetary_value, ntile_demo,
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
INTO #rf_scores FROM scores AS s;

-- 3. Segment size, revenue share and order-weighted average order value.
;WITH summary AS (
    SELECT segment, COUNT_BIG(*) AS buyers, SUM(frequency_orders) AS orders,
           SUM(monetary_value) AS revenue,
           AVG(CAST(recency_days AS DECIMAL(18,2))) AS avg_days
    FROM #rf_scores GROUP BY segment
)
SELECT segment, buyers,
       CAST(100.0 * buyers / SUM(buyers) OVER () AS DECIMAL(6,2)) AS buyer_pct,
       orders, revenue,
       CAST(100.0 * revenue / SUM(revenue) OVER () AS DECIMAL(6,2)) AS revenue_pct,
       CAST(1.0 * revenue / NULLIF(orders, 0) AS DECIMAL(28,2)) AS avg_order_value,
       CAST(avg_days AS DECIMAL(18,1)) AS avg_recency_days
FROM summary ORDER BY revenue DESC, segment;

-- 4. Show where standard NTILE would split buyers with the same order count.
SELECT frequency_orders, COUNT_BIG(*) AS buyers, MIN(ntile_demo) AS first_tile,
       MAX(ntile_demo) AS last_tile, MIN(f_score) AS assigned_frequency_score
FROM #rf_scores GROUP BY frequency_orders ORDER BY frequency_orders;

-- 5. Reconcile the buyer-level output against the eligible order population.
SELECT o.orders AS source_orders, s.orders AS scored_orders,
       o.sales AS source_sales, s.sales AS scored_sales,
       CASE WHEN o.orders = s.orders AND o.sales = s.sales
                  AND o.buyers = s.buyers AND s.buyers = s.unique_buyers
                  AND s.invalid_scores = 0 THEN 'PASS' ELSE 'REVIEW' END AS result
FROM (SELECT COUNT_BIG(*) AS orders, COUNT_BIG(DISTINCT customer_key) AS buyers,
             SUM(known_sales) AS sales FROM #rf_orders WHERE eligibility = 'Eligible') AS o
CROSS JOIN (SELECT SUM(frequency_orders) AS orders, SUM(monetary_value) AS sales,
                   COUNT_BIG(*) AS buyers, COUNT_BIG(DISTINCT customer_key) AS unique_buyers,
                   COUNT_BIG(CASE WHEN r_score NOT BETWEEN 1 AND 5
                                    OR f_score NOT BETWEEN 1 AND 5
                                    OR m_score NOT BETWEEN 1 AND 5 THEN 1 END) AS invalid_scores
            FROM #rf_scores) AS s;

-- 6. Customer detail. Keep this grid private. Share aggregated results on GitHub.
SELECT customer_key, first_purchase, last_purchase, recency_days, frequency_orders,
       monetary_value, r_score, f_score, m_score, rfm_code, segment
FROM #rf_scores ORDER BY monetary_value DESC, customer_key;

DROP TABLE #rf_lines, #rf_orders, #rf_buyers, #rf_scores;
GO
