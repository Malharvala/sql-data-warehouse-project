/*
  Analytics 07 | Business insights and recommendations
  Run after both Step 06 checks pass, between warehouse refreshes.
  Read-only. Each grid covers all available history. Percentages use 0-100.
  Customer metrics use eligible orders. Product metrics include all sales lines.
  Do not add the two revenue totals together. Actions are hypotheses to test.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;

-- 1. How much eligible spending comes from repeat buyers?
-- Includes their first orders. This is not a time-based retention rate.
WITH base AS (
    SELECT MAX(reference_date) AS as_of_date, COUNT_BIG(*) AS buyers,
           SUM(frequency_orders) AS eligible_orders, SUM(monetary_value) AS eligible_sales,
           COUNT_BIG(CASE WHEN frequency_orders >= 2 THEN 1 END) AS repeat_buyers,
           SUM(CASE WHEN frequency_orders >= 2 THEN monetary_value ELSE 0 END) AS repeat_buyer_sales
    FROM gold.report_customers
)
SELECT b.*,
       CAST(100.0 * repeat_buyers / NULLIF(buyers,0) AS DECIMAL(10,2)) AS repeat_buyer_pct,
       CAST(100.0 * repeat_buyer_sales / NULLIF(eligible_sales,0) AS DECIMAL(10,2)) AS repeat_buyer_sales_pct,
       CAST(1.0 * eligible_sales / NULLIF(eligible_orders,0) AS DECIMAL(24,2)) AS avg_order_value
FROM base b;

-- 2. Which segments contribute the most? At-risk sales are past purchases,
-- not a forecast of lost sales. Compare campaigns against a holdout group.
WITH segments AS (
    SELECT segment, COUNT_BIG(*) AS buyers, SUM(monetary_value) AS sales,
           SUM(frequency_orders) AS orders
    FROM gold.report_customers GROUP BY segment
)
SELECT segment, buyers, sales,
       CAST(100.0 * sales / NULLIF(SUM(sales) OVER (),0) AS DECIMAL(10,2)) AS sales_share_pct,
       CAST(1.0 * sales / NULLIF(orders,0) AS DECIMAL(24,2)) AS avg_order_value,
       CASE segment
         WHEN 'At risk' THEN 'Test a win-back message and measure incremental orders.'
         WHEN 'Champions' THEN 'Test early access and compare repeat spending.'
         WHEN 'Recent first-time buyers' THEN 'Test a follow-up and track second purchases.'
         WHEN 'Loyal buyers' THEN 'Test complementary products and track gross profit per buyer.'
         WHEN 'Inactive one-order buyers' THEN 'Test a low-cost reminder before offering discounts.'
         WHEN 'High spenders' THEN 'Test premium recommendations and track profit per buyer.'
         ELSE 'Compare purchase frequency by first purchase month.'
       END AS suggested_test
FROM segments ORDER BY sales DESC, segment;

-- 3. Where is profitability uncertain? Keep all known revenue visible.
-- Only report a category's full margin when every line has valid inputs.
WITH categories AS (
    SELECT category_id, SUM(sales_lines) AS sales_lines, SUM(known_revenue) AS known_sales,
           SUM(missing_amount_lines) AS missing_amount_lines,
           SUM(uncosted_lines) AS uncosted_lines, SUM(gross_profit) AS covered_product_profit
    FROM gold.report_products GROUP BY category_id
)
SELECT category_id, sales_lines, known_sales, missing_amount_lines, uncosted_lines,
       CAST(100.0 * (sales_lines - uncosted_lines) / NULLIF(sales_lines,0) AS DECIMAL(10,2)) AS cost_coverage_pct,
       CASE WHEN uncosted_lines = 0 THEN covered_product_profit END AS gross_profit,
       CASE WHEN uncosted_lines = 0 THEN
           CAST(100.0 * covered_product_profit / NULLIF(known_sales,0) AS DECIMAL(28,2))
       END AS gross_margin_pct,
       CASE WHEN category_id IS NULL THEN 'Resolve unmatched product versions.'
            WHEN uncosted_lines > 0 THEN 'Check quantities, amounts and historical costs.'
            WHEN known_sales <= 0 THEN 'Review nonpositive revenue.'
            WHEN covered_product_profit < 0 THEN 'Investigate pricing and unit costs.'
            ELSE 'Compare category profit with sales volume.' END AS next_action
FROM categories ORDER BY uncosted_lines DESC, known_sales DESC, category_id;

-- 4. Which high-revenue products trail their peers?
-- Top three by known sales per category among fully costed, positive-sales
-- products. Benchmark = total peer profit / total peer sales, excluding self.
WITH ranked AS (
    SELECT category_id, product_number, product_name, known_revenue, gross_profit, gross_margin_pct,
           ROW_NUMBER() OVER (PARTITION BY category_id ORDER BY known_revenue DESC, product_number) AS sales_rank,
           SUM(gross_profit) OVER (PARTITION BY category_id) - gross_profit AS peer_profit,
           SUM(known_revenue) OVER (PARTITION BY category_id) - known_revenue AS peer_sales
    FROM gold.report_products
    WHERE product_status = 'IDENTIFIED' AND gross_profit IS NOT NULL AND known_revenue > 0
), comparison AS (
    SELECT *, CAST(100.0 * peer_profit / NULLIF(peer_sales,0) AS DECIMAL(28,2)) AS peer_margin_pct
    FROM ranked WHERE sales_rank <= 3
)
SELECT category_id, sales_rank, product_number, product_name, known_revenue, gross_profit,
       gross_margin_pct, peer_margin_pct, gross_margin_pct - peer_margin_pct AS margin_gap_pp,
       CASE WHEN gross_profit < 0 THEN 'Check costs and pricing before promoting.'
            WHEN peer_sales = 0 THEN 'No eligible peer. Compare with prior periods.'
            WHEN gross_margin_pct < peer_margin_pct THEN 'Review discounts and supplier costs.'
            ELSE 'Check stock availability before testing a promotion.' END AS next_action
FROM comparison ORDER BY category_id, sales_rank;
