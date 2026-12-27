/*
  DataWarehouse | Gold star schema | SQL Server 2017+ / SSMS
  Run after the Silver refresh. Creates or alters three views only.
  Keys reuse the unique Silver CRM IDs. They are not generated warehouse IDs.
  A product key identifies a version, not a family of versions.
  Use the same Silver snapshot for all three views when exporting.
*/
USE DataWarehouse;
GO
IF SCHEMA_ID(N'gold') IS NULL
    EXEC(N'CREATE SCHEMA gold AUTHORIZATION dbo');
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- One customer per cst_id. Leave ambiguous ERP lookups unresolved.
CREATE OR ALTER VIEW gold.dim_customers AS
WITH demographics AS (
    SELECT cid, MAX(bdate) AS birthdate, MAX(gen) AS gender
    FROM silver.erp_cust_az12
    GROUP BY cid HAVING COUNT_BIG(*) = 1
), locations AS (
    SELECT cid, MAX(cntry) AS country
    FROM silver.erp_loc_a101
    GROUP BY cid HAVING COUNT_BIG(*) = 1
)
SELECT c.cst_id AS customer_key,
       c.cst_key AS customer_number,
       c.cst_firstname AS first_name,
       c.cst_lastname AS last_name,
       l.country,
       c.cst_marital_status AS marital_status,
       CASE WHEN c.cst_gndr IN ('Male','Female') THEN c.cst_gndr
            WHEN d.gender IN ('Male','Female') THEN d.gender
            ELSE 'n/a' END AS gender,
       d.birthdate,
       c.cst_create_date AS create_date
FROM silver.crm_cust_info AS c
LEFT JOIN demographics AS d ON c.cst_key = d.cid
LEFT JOIN locations AS l ON c.cst_key = l.cid;
GO

-- One row per product version. Period boundaries are inclusive.
CREATE OR ALTER VIEW gold.dim_products AS
WITH categories AS (
    SELECT id, MAX(cat) AS category, MAX(subcat) AS subcategory,
           MAX(maintenance) AS maintenance
    FROM silver.erp_px_cat_g1v2
    GROUP BY id HAVING COUNT_BIG(*) = 1
)
SELECT p.prd_id AS product_key,
       p.prd_key AS product_number,
       p.prd_nm AS product_name,
       p.cat_id AS category_id,
       e.category, e.subcategory, e.maintenance,
       p.prd_cost AS cost,
       p.prd_line AS product_line,
       p.prd_start_dt AS start_date,
       p.prd_end_dt AS end_date,
       CASE WHEN p.prd_end_dt IS NULL THEN 1 ELSE 0 END AS is_open_ended
FROM silver.crm_prd_info AS p
LEFT JOIN categories AS e ON e.id = p.cat_id;
GO

-- One row per Silver order line. Keep repeated lines and unresolved measures.
-- The aggregate returns one result even for zero or multiple candidates.
CREATE OR ALTER VIEW gold.fact_sales AS
WITH customers AS (
    SELECT customer_key, COUNT_BIG(*) AS matches_found
    FROM gold.dim_customers
    GROUP BY customer_key
)
SELECT s.sls_ord_num AS order_number,
       CASE WHEN p.matches_found = 1 THEN p.matched_key END AS product_key,
       CASE WHEN c.matches_found = 1 THEN c.customer_key END AS customer_key,
       s.sls_order_dt AS order_date,
       s.sls_ship_dt AS shipping_date,
       s.sls_due_dt AS due_date,
       s.sls_sales AS sales_amount,
       s.sls_quantity AS quantity,
       s.sls_price AS price,
       s.sls_prd_key AS source_product_number,
       s.sls_cust_id AS source_customer_id,
       CASE WHEN s.sls_order_dt IS NULL THEN 'MISSING_DATE'
            WHEN p.matches_found = 0 THEN 'UNMATCHED'
            WHEN p.matches_found > 1 THEN 'AMBIGUOUS'
            ELSE 'MATCHED' END AS product_status,
       CASE WHEN c.matches_found IS NULL THEN 'UNMATCHED'
            WHEN c.matches_found > 1 THEN 'AMBIGUOUS'
            ELSE 'MATCHED' END AS customer_status
FROM silver.crm_sales_details AS s
LEFT JOIN customers AS c ON s.sls_cust_id = c.customer_key
OUTER APPLY (
    SELECT COUNT_BIG(*) AS matches_found, MIN(d.product_key) AS matched_key
    FROM gold.dim_products AS d
    WHERE d.product_number = s.sls_prd_key
      AND s.sls_order_dt >= d.start_date
      AND (d.end_date IS NULL OR s.sls_order_dt <= d.end_date)
) AS p;
GO
