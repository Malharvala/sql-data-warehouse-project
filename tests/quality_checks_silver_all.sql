/*
  Silver CRM + ERP checks | SSMS | Run the whole file after committing the load.
  Requires all six Bronze and Silver tables. Does not modify warehouse records.
  Run between refreshes. A finding counts a returned row or group, not a unique defect.
  @detail_check = 0 gives summary and sales totals. Use 1..49 for one detail grid,
  or -1 for all detail grids. Detail queries can show customer information.
  Rules assume continuous product history, whole-unit prices and gross sales.
  Review policy exceptions such as unknown costs before changing source data.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
DECLARE @detail_check INT = 0;
IF @detail_check IS NULL OR @detail_check NOT BETWEEN -1 AND 49
    THROW 51500, 'Choose -1, 0 or a check number from 1 through 49.', 1;

DECLARE @results TABLE (check_id INT PRIMARY KEY, entity VARCHAR(30),
    check_name VARCHAR(120), findings BIGINT);

-- 01 | Customer | Empty or mismatched load
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 1, 'Customer', 'Empty or mismatched load', COUNT_BIG(*)
FROM (
    SELECT b.expected_rows, s.actual_rows
    FROM (SELECT COUNT_BIG(DISTINCT cst_id) AS expected_rows FROM bronze.crm_cust_info) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_cust_info) AS s
    WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
) AS issues;

-- 02 | Customer | Null or repeated ID
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 2, 'Customer', 'Null or repeated ID', COUNT_BIG(*)
FROM (
    SELECT cst_id, COUNT_BIG(*) AS copies
    FROM silver.crm_cust_info
    GROUP BY cst_id
    HAVING cst_id IS NULL OR COUNT_BIG(*) > 1
) AS issues;

-- 03 | Customer | Missing or unexpected IDs
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 3, 'Customer', 'Missing or unexpected IDs', COUNT_BIG(*)
FROM (
    SELECT b.cst_id AS bronze_id, s.cst_id AS silver_id
    FROM (SELECT DISTINCT cst_id FROM bronze.crm_cust_info WHERE cst_id IS NOT NULL) AS b
    FULL OUTER JOIN silver.crm_cust_info AS s ON s.cst_id = b.cst_id
    WHERE b.cst_id IS NULL OR s.cst_id IS NULL
) AS issues;

-- 04 | Customer | Missing business key
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 4, 'Customer', 'Missing business key', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_cust_info AS s
    WHERE NULLIF(TRIM(cst_key), N'') IS NULL
) AS issues;

-- 05 | Customer | Repeated business key
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 5, 'Customer', 'Repeated business key', COUNT_BIG(*)
FROM (
    SELECT cst_key, COUNT_BIG(*) AS copies
    FROM silver.crm_cust_info
    GROUP BY cst_key HAVING COUNT_BIG(*) > 1
) AS issues;

-- 06 | Customer | Outer spaces
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 6, 'Customer', 'Outer spaces', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_cust_info AS s
    WHERE DATALENGTH(cst_key) <> DATALENGTH(TRIM(cst_key))
       OR DATALENGTH(cst_firstname) <> DATALENGTH(TRIM(cst_firstname))
       OR DATALENGTH(cst_lastname) <> DATALENGTH(TRIM(cst_lastname))
       OR DATALENGTH(cst_gndr) <> DATALENGTH(TRIM(cst_gndr))
       OR DATALENGTH(cst_marital_status) <> DATALENGTH(TRIM(cst_marital_status))
) AS issues;

-- 07 | Customer | Unexpected gender or marital status
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 7, 'Customer', 'Unexpected gender or marital status', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_cust_info AS s
    WHERE cst_gndr IS NULL OR cst_gndr COLLATE Latin1_General_100_BIN2 NOT IN ('Male','Female','n/a')
       OR cst_marital_status IS NULL
       OR cst_marital_status COLLATE Latin1_General_100_BIN2 NOT IN ('Married','Single','n/a')
) AS issues;

-- 08 | Customer | Latest creation date not retained
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 8, 'Customer', 'Latest creation date not retained', COUNT_BIG(*)
FROM (
    SELECT s.cst_id, s.cst_create_date, b.latest_date
    FROM silver.crm_cust_info AS s
    JOIN (SELECT cst_id, MAX(cst_create_date) AS latest_date
          FROM bronze.crm_cust_info GROUP BY cst_id) AS b ON s.cst_id = b.cst_id
    WHERE s.cst_create_date <> b.latest_date
       OR (s.cst_create_date IS NULL AND b.latest_date IS NOT NULL)
       OR (s.cst_create_date IS NOT NULL AND b.latest_date IS NULL)
) AS issues;

-- 09 | Product | Empty or mismatched load
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 9, 'Product', 'Empty or mismatched load', COUNT_BIG(*)
FROM (
    SELECT b.expected_rows, s.actual_rows
    FROM (SELECT COUNT_BIG(*) AS expected_rows FROM bronze.crm_prd_info) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_prd_info) AS s
    WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
) AS issues;

-- 10 | Product | Null or repeated ID
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 10, 'Product', 'Null or repeated ID', COUNT_BIG(*)
FROM (
    SELECT prd_id, COUNT_BIG(*) AS copies
    FROM silver.crm_prd_info
    GROUP BY prd_id
    HAVING prd_id IS NULL OR COUNT_BIG(*) > 1
) AS issues;

-- 11 | Product | Missing or unexpected IDs
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 11, 'Product', 'Missing or unexpected IDs', COUNT_BIG(*)
FROM (
    SELECT b.prd_id AS bronze_id, s.prd_id AS silver_id
    FROM (SELECT DISTINCT prd_id FROM bronze.crm_prd_info WHERE prd_id IS NOT NULL) AS b
    FULL OUTER JOIN silver.crm_prd_info AS s ON s.prd_id = b.prd_id
    WHERE b.prd_id IS NULL OR s.prd_id IS NULL
) AS issues;

-- 12 | Product | Missing category, key or name
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 12, 'Product', 'Missing category, key or name', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE NULLIF(TRIM(cat_id), N'') IS NULL OR NULLIF(TRIM(prd_key), N'') IS NULL OR NULLIF(TRIM(prd_nm), N'') IS NULL
) AS issues;

-- 13 | Product | Outer spaces
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 13, 'Product', 'Outer spaces', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE DATALENGTH(cat_id) <> DATALENGTH(TRIM(cat_id))
       OR DATALENGTH(prd_key) <> DATALENGTH(TRIM(prd_key))
       OR DATALENGTH(prd_nm) <> DATALENGTH(TRIM(prd_nm))
       OR DATALENGTH(prd_line) <> DATALENGTH(TRIM(prd_line))
) AS issues;

-- 14 | Product | Missing or negative cost
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 14, 'Product', 'Missing or negative cost', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE prd_cost IS NULL OR prd_cost < 0
) AS issues;

-- 15 | Product | Unexpected product line
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 15, 'Product', 'Unexpected product line', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE prd_line IS NULL OR prd_line COLLATE Latin1_General_100_BIN2
        NOT IN ('Mountain','Road','Other Sales','Touring','n/a')
) AS issues;

-- 16 | Product | Category absent from ERP
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 16, 'Product', 'Category absent from ERP', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE NOT EXISTS (SELECT 1 FROM bronze.erp_px_cat_g1v2 AS e
                      WHERE TRIM(e.id) = s.cat_id)
) AS issues;

-- 17 | Product | Incorrect product key split
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 17, 'Product', 'Incorrect product key split', COUNT_BIG(*)
FROM (
    SELECT s.prd_id, b.prd_key AS source_key, s.cat_id, s.prd_key
    FROM silver.crm_prd_info AS s
    JOIN bronze.crm_prd_info AS b ON b.prd_id = s.prd_id
    WHERE b.prd_key IS NULL OR TRIM(b.prd_key) NOT LIKE '__-__-_%'
       OR s.cat_id <> REPLACE(LEFT(TRIM(b.prd_key), 5), '-', '_')
       OR s.prd_key <> SUBSTRING(TRIM(b.prd_key), 7, 50)
) AS issues;

-- 18 | Product | Open versions per category and key
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 18, 'Product', 'Open versions per category and key', COUNT_BIG(*)
FROM (
    SELECT cat_id, prd_key, COUNT_BIG(CASE WHEN prd_end_dt IS NULL THEN 1 END) AS open_versions
    FROM silver.crm_prd_info
    GROUP BY cat_id, prd_key
    HAVING COUNT_BIG(CASE WHEN prd_end_dt IS NULL THEN 1 END) <> 1
) AS issues;

-- 19 | Product | Invalid or noncontiguous history
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 19, 'Product', 'Invalid or noncontiguous history', COUNT_BIG(*)
FROM (
    SELECT h.*
    FROM (
        SELECT prd_id, cat_id, prd_key, prd_start_dt, prd_end_dt,
               LEAD(prd_start_dt) OVER (
                   PARTITION BY cat_id, prd_key ORDER BY prd_start_dt, prd_id
               ) AS next_start
        FROM silver.crm_prd_info
    ) AS h
    WHERE prd_start_dt IS NULL OR prd_end_dt < prd_start_dt
       OR (next_start IS NULL AND prd_end_dt IS NOT NULL)
       OR (next_start IS NOT NULL AND
           (prd_end_dt IS NULL OR DATEDIFF(DAY, prd_end_dt, next_start) <> 1))
) AS issues;

-- 20 | Sales | Empty or mismatched load
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 20, 'Sales', 'Empty or mismatched load', COUNT_BIG(*)
FROM (
    SELECT b.expected_rows, s.actual_rows
    FROM (SELECT COUNT_BIG(*) AS expected_rows FROM bronze.crm_sales_details) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_sales_details) AS s
    WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
) AS issues;

-- 21 | Sales | Missing order or product key
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 21, 'Sales', 'Missing order or product key', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE NULLIF(TRIM(sls_ord_num), N'') IS NULL OR NULLIF(TRIM(sls_prd_key), N'') IS NULL
) AS issues;

-- 22 | Sales | Outer spaces
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 22, 'Sales', 'Outer spaces', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE DATALENGTH(sls_ord_num) <> DATALENGTH(TRIM(sls_ord_num))
       OR DATALENGTH(sls_prd_key) <> DATALENGTH(TRIM(sls_prd_key))
) AS issues;

-- 23 | Sales | Missing or inconsistent dates
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 23, 'Sales', 'Missing or inconsistent dates', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE sls_order_dt IS NULL OR sls_ship_dt IS NULL OR sls_due_dt IS NULL
       OR sls_order_dt > sls_ship_dt OR sls_order_dt > sls_due_dt
) AS issues;

-- 24 | Sales | Sales amount, price or quantity
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 24, 'Sales', 'Sales amount, price or quantity', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE sls_sales IS NULL OR sls_quantity IS NULL OR sls_price IS NULL
       OR sls_sales <= 0 OR sls_quantity <= 0 OR sls_price <= 0
       OR sls_sales <> CAST(sls_quantity AS BIGINT) * sls_price
) AS issues;

-- 25 | Sales | Customer absent from Silver
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 25, 'Sales', 'Customer absent from Silver', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE NOT EXISTS (SELECT 1 FROM silver.crm_cust_info AS c
                      WHERE c.cst_id = s.sls_cust_id)
) AS issues;

-- 26 | Sales | Product absent from Silver
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 26, 'Sales', 'Product absent from Silver', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE NOT EXISTS (SELECT 1 FROM silver.crm_prd_info AS p
                      WHERE p.prd_key = s.sls_prd_key)
) AS issues;

-- 27 | Sales | Order date matches zero or multiple versions
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 27, 'Sales', 'Order date matches zero or multiple versions', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE sls_order_dt IS NOT NULL AND
          (SELECT COUNT_BIG(*) FROM silver.crm_prd_info AS p
           WHERE p.prd_key = s.sls_prd_key
             AND s.sls_order_dt >= p.prd_start_dt
             AND (p.prd_end_dt IS NULL OR s.sls_order_dt <= p.prd_end_dt)) <> 1
) AS issues;

-- 28 | Demographics | Empty or mismatched load
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 28, 'Demographics', 'Empty or mismatched load', COUNT_BIG(*)
FROM (
    SELECT b.source_rows, s.target_rows
    FROM (SELECT COUNT_BIG(*) AS source_rows FROM bronze.erp_cust_az12) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS target_rows FROM silver.erp_cust_az12) AS s
    WHERE b.source_rows = 0 OR b.source_rows <> s.target_rows
) AS issues;

-- 29 | Demographics | Missing or repeated ID
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 29, 'Demographics', 'Missing or repeated ID', COUNT_BIG(*)
FROM (
    SELECT cid, COUNT_BIG(*) AS copies FROM silver.erp_cust_az12
    GROUP BY cid HAVING NULLIF(TRIM(cid), '') IS NULL OR COUNT_BIG(*) > 1
) AS issues;

-- 30 | Demographics | Normalized ID set differs from Bronze
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 30, 'Demographics', 'Normalized ID set differs from Bronze', COUNT_BIG(*)
FROM (
    SELECT b.normalized_id, s.cid AS silver_id
    FROM (SELECT DISTINCT NULLIF(TRIM(CASE WHEN UPPER(LEFT(TRIM(cid),3)) = 'NAS' THEN SUBSTRING(TRIM(cid),4,50) ELSE TRIM(cid) END), '') AS normalized_id
          FROM bronze.erp_cust_az12) AS b
    FULL OUTER JOIN silver.erp_cust_az12 AS s ON s.cid = b.normalized_id
    WHERE b.normalized_id IS NULL OR s.cid IS NULL
) AS issues;

-- 31 | Demographics | No unique CRM customer match
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 31, 'Demographics', 'No unique CRM customer match', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_cust_az12 AS s
    WHERE (SELECT COUNT_BIG(*) FROM silver.crm_cust_info AS c
           WHERE c.cst_key = s.cid) <> 1
) AS issues;

-- 32 | Demographics | Residual prefix or outer spaces
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 32, 'Demographics', 'Residual prefix or outer spaces', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_cust_az12 AS s
    WHERE UPPER(LEFT(cid,3)) = 'NAS' OR DATALENGTH(cid) <> DATALENGTH(TRIM(cid))
) AS issues;

-- 33 | Demographics | Future date of birth
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 33, 'Demographics', 'Future date of birth', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_cust_az12 AS s
    WHERE bdate > CONVERT(DATE, GETDATE())
) AS issues;

-- 34 | Demographics | Unexpected gender label
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 34, 'Demographics', 'Unexpected gender label', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_cust_az12 AS s
    WHERE gen IS NULL OR gen COLLATE Latin1_General_100_BIN2 NOT IN ('Male','Female','n/a')
       OR DATALENGTH(gen) <> DATALENGTH(TRIM(gen))
) AS issues;

-- 35 | Demographics | Conflicting known CRM and ERP gender
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 35, 'Demographics', 'Conflicting known CRM and ERP gender', COUNT_BIG(*)
FROM (
    SELECT e.cid, e.gen AS erp_gender, c.cst_gndr AS crm_gender
    FROM silver.erp_cust_az12 AS e
    JOIN silver.crm_cust_info AS c ON c.cst_key = e.cid
    WHERE e.gen IN ('Male','Female') AND c.cst_gndr IN ('Male','Female')
      AND e.gen <> c.cst_gndr
) AS issues;

-- 36 | Locations | Empty or mismatched load
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 36, 'Locations', 'Empty or mismatched load', COUNT_BIG(*)
FROM (
    SELECT b.source_rows, s.target_rows
    FROM (SELECT COUNT_BIG(*) AS source_rows FROM bronze.erp_loc_a101) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS target_rows FROM silver.erp_loc_a101) AS s
    WHERE b.source_rows = 0 OR b.source_rows <> s.target_rows
) AS issues;

-- 37 | Locations | Missing or repeated ID
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 37, 'Locations', 'Missing or repeated ID', COUNT_BIG(*)
FROM (
    SELECT cid, COUNT_BIG(*) AS copies FROM silver.erp_loc_a101
    GROUP BY cid HAVING NULLIF(TRIM(cid), '') IS NULL OR COUNT_BIG(*) > 1
) AS issues;

-- 38 | Locations | Normalized ID set differs from Bronze
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 38, 'Locations', 'Normalized ID set differs from Bronze', COUNT_BIG(*)
FROM (
    SELECT b.normalized_id, s.cid AS silver_id
    FROM (SELECT DISTINCT NULLIF(TRIM(REPLACE(cid, '-', '')), '') AS normalized_id
          FROM bronze.erp_loc_a101) AS b
    FULL OUTER JOIN silver.erp_loc_a101 AS s ON s.cid = b.normalized_id
    WHERE b.normalized_id IS NULL OR s.cid IS NULL
) AS issues;

-- 39 | Locations | No unique CRM customer match
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 39, 'Locations', 'No unique CRM customer match', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_loc_a101 AS s
    WHERE (SELECT COUNT_BIG(*) FROM silver.crm_cust_info AS c
           WHERE c.cst_key = s.cid) <> 1
) AS issues;

-- 40 | Locations | Hyphen or outer spaces in ID
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 40, 'Locations', 'Hyphen or outer spaces in ID', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_loc_a101 AS s
    WHERE cid LIKE '%-%' OR DATALENGTH(cid) <> DATALENGTH(TRIM(cid))
) AS issues;

-- 41 | Locations | Blank, padded or abbreviated country
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 41, 'Locations', 'Blank, padded or abbreviated country', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_loc_a101 AS s
    WHERE NULLIF(TRIM(cntry), '') IS NULL OR UPPER(TRIM(cntry)) IN ('DE','US','USA')
       OR DATALENGTH(cntry) <> DATALENGTH(TRIM(cntry))
) AS issues;

-- 42 | Locations | Country differs from source mapping
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 42, 'Locations', 'Country differs from source mapping', COUNT_BIG(*)
FROM (
    SELECT s.cid, b.cntry AS raw_country, s.cntry AS silver_country
    FROM silver.erp_loc_a101 AS s
    JOIN (SELECT TRIM(REPLACE(cid, '-', '')) AS customer_id, cntry FROM bronze.erp_loc_a101) AS b
      ON s.cid = b.customer_id
    WHERE s.cntry COLLATE Latin1_General_100_BIN2 <>
          CASE WHEN NULLIF(TRIM(b.cntry), '') IS NULL THEN N'n/a'
               WHEN UPPER(TRIM(b.cntry)) IN ('DE','GERMANY') THEN N'Germany'
               WHEN UPPER(TRIM(b.cntry)) IN ('US','USA','UNITED STATES') THEN N'United States'
               ELSE TRIM(b.cntry) END
) AS issues;

-- 43 | Categories | Empty or mismatched load
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 43, 'Categories', 'Empty or mismatched load', COUNT_BIG(*)
FROM (
    SELECT b.source_rows, s.target_rows
    FROM (SELECT COUNT_BIG(*) AS source_rows FROM bronze.erp_px_cat_g1v2) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS target_rows FROM silver.erp_px_cat_g1v2) AS s
    WHERE b.source_rows = 0 OR b.source_rows <> s.target_rows
) AS issues;

-- 44 | Categories | Missing or repeated ID
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 44, 'Categories', 'Missing or repeated ID', COUNT_BIG(*)
FROM (
    SELECT id, COUNT_BIG(*) AS copies FROM silver.erp_px_cat_g1v2
    GROUP BY id HAVING NULLIF(TRIM(id), '') IS NULL OR COUNT_BIG(*) > 1
) AS issues;

-- 45 | Categories | Normalized ID set differs from Bronze
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 45, 'Categories', 'Normalized ID set differs from Bronze', COUNT_BIG(*)
FROM (
    SELECT b.normalized_id, s.id AS silver_id
    FROM (SELECT DISTINCT NULLIF(UPPER(TRIM(id)), '') AS normalized_id
          FROM bronze.erp_px_cat_g1v2) AS b
    FULL OUTER JOIN silver.erp_px_cat_g1v2 AS s ON s.id = b.normalized_id
    WHERE b.normalized_id IS NULL OR s.id IS NULL
) AS issues;

-- 46 | Categories | Missing or padded labels
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 46, 'Categories', 'Missing or padded labels', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_px_cat_g1v2 AS s
    WHERE NULLIF(TRIM(cat), '') IS NULL OR NULLIF(TRIM(subcat), '') IS NULL
       OR DATALENGTH(cat) <> DATALENGTH(TRIM(cat))
       OR DATALENGTH(subcat) <> DATALENGTH(TRIM(subcat))
) AS issues;

-- 47 | Categories | Category ID casing or spaces
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 47, 'Categories', 'Category ID casing or spaces', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_px_cat_g1v2 AS s
    WHERE id COLLATE Latin1_General_100_BIN2 <> UPPER(id)
       OR DATALENGTH(id) <> DATALENGTH(TRIM(id))
) AS issues;

-- 48 | Categories | Invalid maintenance flag
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 48, 'Categories', 'Invalid maintenance flag', COUNT_BIG(*)
FROM (
    SELECT s.* FROM silver.erp_px_cat_g1v2 AS s
    WHERE maintenance IS NULL OR maintenance COLLATE Latin1_General_100_BIN2 NOT IN ('Yes','No')
       OR DATALENGTH(maintenance) <> DATALENGTH(TRIM(maintenance))
) AS issues;

-- 49 | Categories | No unique Silver category for product
INSERT INTO @results (check_id, entity, check_name, findings)
SELECT 49, 'Categories', 'No unique Silver category for product', COUNT_BIG(*)
FROM (
    SELECT p.prd_id, p.cat_id, p.prd_key FROM silver.crm_prd_info AS p
    WHERE (SELECT COUNT_BIG(*) FROM silver.erp_px_cat_g1v2 AS e
           WHERE e.id = p.cat_id) <> 1
) AS issues;

SELECT check_id, entity, check_name, findings,
       CASE WHEN findings = 0 THEN 'PASS' ELSE 'REVIEW' END AS result
FROM @results ORDER BY check_id;

-- Sales amounts can change after correction. SUM ignores NULL amounts.
SELECT 'Bronze' AS layer, COUNT_BIG(*) AS line_count,
       SUM(CAST(sls_quantity AS BIGINT)) AS units,
       SUM(CAST(sls_sales AS BIGINT)) AS revenue,
       COUNT_BIG(*) - COUNT_BIG(sls_sales) AS missing_amounts
FROM bronze.crm_sales_details
UNION ALL
SELECT 'Silver', COUNT_BIG(*), SUM(CAST(sls_quantity AS BIGINT)),
       SUM(CAST(sls_sales AS BIGINT)), COUNT_BIG(*) - COUNT_BIG(sls_sales)
FROM silver.crm_sales_details;

-- 01 | Customer | Empty or mismatched load
IF @detail_check IN (-1, 1)
BEGIN
    SELECT 1 AS quality_check_id, issues.*
    FROM (
        SELECT b.expected_rows, s.actual_rows
        FROM (SELECT COUNT_BIG(DISTINCT cst_id) AS expected_rows FROM bronze.crm_cust_info) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_cust_info) AS s
        WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
    ) AS issues;
END;

-- 02 | Customer | Null or repeated ID
IF @detail_check IN (-1, 2)
BEGIN
    SELECT 2 AS quality_check_id, issues.*
    FROM (
        SELECT cst_id, COUNT_BIG(*) AS copies
        FROM silver.crm_cust_info
        GROUP BY cst_id
        HAVING cst_id IS NULL OR COUNT_BIG(*) > 1
    ) AS issues;
END;

-- 03 | Customer | Missing or unexpected IDs
IF @detail_check IN (-1, 3)
BEGIN
    SELECT 3 AS quality_check_id, issues.*
    FROM (
        SELECT b.cst_id AS bronze_id, s.cst_id AS silver_id
        FROM (SELECT DISTINCT cst_id FROM bronze.crm_cust_info WHERE cst_id IS NOT NULL) AS b
        FULL OUTER JOIN silver.crm_cust_info AS s ON s.cst_id = b.cst_id
        WHERE b.cst_id IS NULL OR s.cst_id IS NULL
    ) AS issues;
END;

-- 04 | Customer | Missing business key
IF @detail_check IN (-1, 4)
BEGIN
    SELECT 4 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_cust_info AS s
        WHERE NULLIF(TRIM(cst_key), N'') IS NULL
    ) AS issues;
END;

-- 05 | Customer | Repeated business key
IF @detail_check IN (-1, 5)
BEGIN
    SELECT 5 AS quality_check_id, issues.*
    FROM (
        SELECT cst_key, COUNT_BIG(*) AS copies
        FROM silver.crm_cust_info
        GROUP BY cst_key HAVING COUNT_BIG(*) > 1
    ) AS issues;
END;

-- 06 | Customer | Outer spaces
IF @detail_check IN (-1, 6)
BEGIN
    SELECT 6 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_cust_info AS s
        WHERE DATALENGTH(cst_key) <> DATALENGTH(TRIM(cst_key))
           OR DATALENGTH(cst_firstname) <> DATALENGTH(TRIM(cst_firstname))
           OR DATALENGTH(cst_lastname) <> DATALENGTH(TRIM(cst_lastname))
           OR DATALENGTH(cst_gndr) <> DATALENGTH(TRIM(cst_gndr))
           OR DATALENGTH(cst_marital_status) <> DATALENGTH(TRIM(cst_marital_status))
    ) AS issues;
END;

-- 07 | Customer | Unexpected gender or marital status
IF @detail_check IN (-1, 7)
BEGIN
    SELECT 7 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_cust_info AS s
        WHERE cst_gndr IS NULL OR cst_gndr COLLATE Latin1_General_100_BIN2 NOT IN ('Male','Female','n/a')
           OR cst_marital_status IS NULL
           OR cst_marital_status COLLATE Latin1_General_100_BIN2 NOT IN ('Married','Single','n/a')
    ) AS issues;
END;

-- 08 | Customer | Latest creation date not retained
IF @detail_check IN (-1, 8)
BEGIN
    SELECT 8 AS quality_check_id, issues.*
    FROM (
        SELECT s.cst_id, s.cst_create_date, b.latest_date
        FROM silver.crm_cust_info AS s
        JOIN (SELECT cst_id, MAX(cst_create_date) AS latest_date
              FROM bronze.crm_cust_info GROUP BY cst_id) AS b ON s.cst_id = b.cst_id
        WHERE s.cst_create_date <> b.latest_date
           OR (s.cst_create_date IS NULL AND b.latest_date IS NOT NULL)
           OR (s.cst_create_date IS NOT NULL AND b.latest_date IS NULL)
    ) AS issues;
END;

-- 09 | Product | Empty or mismatched load
IF @detail_check IN (-1, 9)
BEGIN
    SELECT 9 AS quality_check_id, issues.*
    FROM (
        SELECT b.expected_rows, s.actual_rows
        FROM (SELECT COUNT_BIG(*) AS expected_rows FROM bronze.crm_prd_info) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_prd_info) AS s
        WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
    ) AS issues;
END;

-- 10 | Product | Null or repeated ID
IF @detail_check IN (-1, 10)
BEGIN
    SELECT 10 AS quality_check_id, issues.*
    FROM (
        SELECT prd_id, COUNT_BIG(*) AS copies
        FROM silver.crm_prd_info
        GROUP BY prd_id
        HAVING prd_id IS NULL OR COUNT_BIG(*) > 1
    ) AS issues;
END;

-- 11 | Product | Missing or unexpected IDs
IF @detail_check IN (-1, 11)
BEGIN
    SELECT 11 AS quality_check_id, issues.*
    FROM (
        SELECT b.prd_id AS bronze_id, s.prd_id AS silver_id
        FROM (SELECT DISTINCT prd_id FROM bronze.crm_prd_info WHERE prd_id IS NOT NULL) AS b
        FULL OUTER JOIN silver.crm_prd_info AS s ON s.prd_id = b.prd_id
        WHERE b.prd_id IS NULL OR s.prd_id IS NULL
    ) AS issues;
END;

-- 12 | Product | Missing category, key or name
IF @detail_check IN (-1, 12)
BEGIN
    SELECT 12 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE NULLIF(TRIM(cat_id), N'') IS NULL OR NULLIF(TRIM(prd_key), N'') IS NULL OR NULLIF(TRIM(prd_nm), N'') IS NULL
    ) AS issues;
END;

-- 13 | Product | Outer spaces
IF @detail_check IN (-1, 13)
BEGIN
    SELECT 13 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE DATALENGTH(cat_id) <> DATALENGTH(TRIM(cat_id))
           OR DATALENGTH(prd_key) <> DATALENGTH(TRIM(prd_key))
           OR DATALENGTH(prd_nm) <> DATALENGTH(TRIM(prd_nm))
           OR DATALENGTH(prd_line) <> DATALENGTH(TRIM(prd_line))
    ) AS issues;
END;

-- 14 | Product | Missing or negative cost
IF @detail_check IN (-1, 14)
BEGIN
    SELECT 14 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE prd_cost IS NULL OR prd_cost < 0
    ) AS issues;
END;

-- 15 | Product | Unexpected product line
IF @detail_check IN (-1, 15)
BEGIN
    SELECT 15 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE prd_line IS NULL OR prd_line COLLATE Latin1_General_100_BIN2
            NOT IN ('Mountain','Road','Other Sales','Touring','n/a')
    ) AS issues;
END;

-- 16 | Product | Category absent from ERP
IF @detail_check IN (-1, 16)
BEGIN
    SELECT 16 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE NOT EXISTS (SELECT 1 FROM bronze.erp_px_cat_g1v2 AS e
                          WHERE TRIM(e.id) = s.cat_id)
    ) AS issues;
END;

-- 17 | Product | Incorrect product key split
IF @detail_check IN (-1, 17)
BEGIN
    SELECT 17 AS quality_check_id, issues.*
    FROM (
        SELECT s.prd_id, b.prd_key AS source_key, s.cat_id, s.prd_key
        FROM silver.crm_prd_info AS s
        JOIN bronze.crm_prd_info AS b ON b.prd_id = s.prd_id
        WHERE b.prd_key IS NULL OR TRIM(b.prd_key) NOT LIKE '__-__-_%'
           OR s.cat_id <> REPLACE(LEFT(TRIM(b.prd_key), 5), '-', '_')
           OR s.prd_key <> SUBSTRING(TRIM(b.prd_key), 7, 50)
    ) AS issues;
END;

-- 18 | Product | Open versions per category and key
IF @detail_check IN (-1, 18)
BEGIN
    SELECT 18 AS quality_check_id, issues.*
    FROM (
        SELECT cat_id, prd_key, COUNT_BIG(CASE WHEN prd_end_dt IS NULL THEN 1 END) AS open_versions
        FROM silver.crm_prd_info
        GROUP BY cat_id, prd_key
        HAVING COUNT_BIG(CASE WHEN prd_end_dt IS NULL THEN 1 END) <> 1
    ) AS issues;
END;

-- 19 | Product | Invalid or noncontiguous history
IF @detail_check IN (-1, 19)
BEGIN
    SELECT 19 AS quality_check_id, issues.*
    FROM (
        SELECT h.*
        FROM (
            SELECT prd_id, cat_id, prd_key, prd_start_dt, prd_end_dt,
                   LEAD(prd_start_dt) OVER (
                       PARTITION BY cat_id, prd_key ORDER BY prd_start_dt, prd_id
                   ) AS next_start
            FROM silver.crm_prd_info
        ) AS h
        WHERE prd_start_dt IS NULL OR prd_end_dt < prd_start_dt
           OR (next_start IS NULL AND prd_end_dt IS NOT NULL)
           OR (next_start IS NOT NULL AND
               (prd_end_dt IS NULL OR DATEDIFF(DAY, prd_end_dt, next_start) <> 1))
    ) AS issues;
END;

-- 20 | Sales | Empty or mismatched load
IF @detail_check IN (-1, 20)
BEGIN
    SELECT 20 AS quality_check_id, issues.*
    FROM (
        SELECT b.expected_rows, s.actual_rows
        FROM (SELECT COUNT_BIG(*) AS expected_rows FROM bronze.crm_sales_details) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_sales_details) AS s
        WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
    ) AS issues;
END;

-- 21 | Sales | Missing order or product key
IF @detail_check IN (-1, 21)
BEGIN
    SELECT 21 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE NULLIF(TRIM(sls_ord_num), N'') IS NULL OR NULLIF(TRIM(sls_prd_key), N'') IS NULL
    ) AS issues;
END;

-- 22 | Sales | Outer spaces
IF @detail_check IN (-1, 22)
BEGIN
    SELECT 22 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE DATALENGTH(sls_ord_num) <> DATALENGTH(TRIM(sls_ord_num))
           OR DATALENGTH(sls_prd_key) <> DATALENGTH(TRIM(sls_prd_key))
    ) AS issues;
END;

-- 23 | Sales | Missing or inconsistent dates
IF @detail_check IN (-1, 23)
BEGIN
    SELECT 23 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE sls_order_dt IS NULL OR sls_ship_dt IS NULL OR sls_due_dt IS NULL
           OR sls_order_dt > sls_ship_dt OR sls_order_dt > sls_due_dt
    ) AS issues;
END;

-- 24 | Sales | Sales amount, price or quantity
IF @detail_check IN (-1, 24)
BEGIN
    SELECT 24 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE sls_sales IS NULL OR sls_quantity IS NULL OR sls_price IS NULL
           OR sls_sales <= 0 OR sls_quantity <= 0 OR sls_price <= 0
           OR sls_sales <> CAST(sls_quantity AS BIGINT) * sls_price
    ) AS issues;
END;

-- 25 | Sales | Customer absent from Silver
IF @detail_check IN (-1, 25)
BEGIN
    SELECT 25 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE NOT EXISTS (SELECT 1 FROM silver.crm_cust_info AS c
                          WHERE c.cst_id = s.sls_cust_id)
    ) AS issues;
END;

-- 26 | Sales | Product absent from Silver
IF @detail_check IN (-1, 26)
BEGIN
    SELECT 26 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE NOT EXISTS (SELECT 1 FROM silver.crm_prd_info AS p
                          WHERE p.prd_key = s.sls_prd_key)
    ) AS issues;
END;

-- 27 | Sales | Order date matches zero or multiple versions
IF @detail_check IN (-1, 27)
BEGIN
    SELECT 27 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE sls_order_dt IS NOT NULL AND
              (SELECT COUNT_BIG(*) FROM silver.crm_prd_info AS p
               WHERE p.prd_key = s.sls_prd_key
                 AND s.sls_order_dt >= p.prd_start_dt
                 AND (p.prd_end_dt IS NULL OR s.sls_order_dt <= p.prd_end_dt)) <> 1
    ) AS issues;
END;

-- 28 | Demographics | Empty or mismatched load
IF @detail_check IN (-1, 28)
BEGIN
    SELECT 28 AS quality_check_id, issues.*
    FROM (
        SELECT b.source_rows, s.target_rows
        FROM (SELECT COUNT_BIG(*) AS source_rows FROM bronze.erp_cust_az12) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS target_rows FROM silver.erp_cust_az12) AS s
        WHERE b.source_rows = 0 OR b.source_rows <> s.target_rows
    ) AS issues;
END;

-- 29 | Demographics | Missing or repeated ID
IF @detail_check IN (-1, 29)
BEGIN
    SELECT 29 AS quality_check_id, issues.*
    FROM (
        SELECT cid, COUNT_BIG(*) AS copies FROM silver.erp_cust_az12
        GROUP BY cid HAVING NULLIF(TRIM(cid), '') IS NULL OR COUNT_BIG(*) > 1
    ) AS issues;
END;

-- 30 | Demographics | Normalized ID set differs from Bronze
IF @detail_check IN (-1, 30)
BEGIN
    SELECT 30 AS quality_check_id, issues.*
    FROM (
        SELECT b.normalized_id, s.cid AS silver_id
        FROM (SELECT DISTINCT NULLIF(TRIM(CASE WHEN UPPER(LEFT(TRIM(cid),3)) = 'NAS' THEN SUBSTRING(TRIM(cid),4,50) ELSE TRIM(cid) END), '') AS normalized_id
              FROM bronze.erp_cust_az12) AS b
        FULL OUTER JOIN silver.erp_cust_az12 AS s ON s.cid = b.normalized_id
        WHERE b.normalized_id IS NULL OR s.cid IS NULL
    ) AS issues;
END;

-- 31 | Demographics | No unique CRM customer match
IF @detail_check IN (-1, 31)
BEGIN
    SELECT 31 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_cust_az12 AS s
        WHERE (SELECT COUNT_BIG(*) FROM silver.crm_cust_info AS c
               WHERE c.cst_key = s.cid) <> 1
    ) AS issues;
END;

-- 32 | Demographics | Residual prefix or outer spaces
IF @detail_check IN (-1, 32)
BEGIN
    SELECT 32 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_cust_az12 AS s
        WHERE UPPER(LEFT(cid,3)) = 'NAS' OR DATALENGTH(cid) <> DATALENGTH(TRIM(cid))
    ) AS issues;
END;

-- 33 | Demographics | Future date of birth
IF @detail_check IN (-1, 33)
BEGIN
    SELECT 33 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_cust_az12 AS s
        WHERE bdate > CONVERT(DATE, GETDATE())
    ) AS issues;
END;

-- 34 | Demographics | Unexpected gender label
IF @detail_check IN (-1, 34)
BEGIN
    SELECT 34 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_cust_az12 AS s
        WHERE gen IS NULL OR gen COLLATE Latin1_General_100_BIN2 NOT IN ('Male','Female','n/a')
           OR DATALENGTH(gen) <> DATALENGTH(TRIM(gen))
    ) AS issues;
END;

-- 35 | Demographics | Conflicting known CRM and ERP gender
IF @detail_check IN (-1, 35)
BEGIN
    SELECT 35 AS quality_check_id, issues.*
    FROM (
        SELECT e.cid, e.gen AS erp_gender, c.cst_gndr AS crm_gender
        FROM silver.erp_cust_az12 AS e
        JOIN silver.crm_cust_info AS c ON c.cst_key = e.cid
        WHERE e.gen IN ('Male','Female') AND c.cst_gndr IN ('Male','Female')
          AND e.gen <> c.cst_gndr
    ) AS issues;
END;

-- 36 | Locations | Empty or mismatched load
IF @detail_check IN (-1, 36)
BEGIN
    SELECT 36 AS quality_check_id, issues.*
    FROM (
        SELECT b.source_rows, s.target_rows
        FROM (SELECT COUNT_BIG(*) AS source_rows FROM bronze.erp_loc_a101) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS target_rows FROM silver.erp_loc_a101) AS s
        WHERE b.source_rows = 0 OR b.source_rows <> s.target_rows
    ) AS issues;
END;

-- 37 | Locations | Missing or repeated ID
IF @detail_check IN (-1, 37)
BEGIN
    SELECT 37 AS quality_check_id, issues.*
    FROM (
        SELECT cid, COUNT_BIG(*) AS copies FROM silver.erp_loc_a101
        GROUP BY cid HAVING NULLIF(TRIM(cid), '') IS NULL OR COUNT_BIG(*) > 1
    ) AS issues;
END;

-- 38 | Locations | Normalized ID set differs from Bronze
IF @detail_check IN (-1, 38)
BEGIN
    SELECT 38 AS quality_check_id, issues.*
    FROM (
        SELECT b.normalized_id, s.cid AS silver_id
        FROM (SELECT DISTINCT NULLIF(TRIM(REPLACE(cid, '-', '')), '') AS normalized_id
              FROM bronze.erp_loc_a101) AS b
        FULL OUTER JOIN silver.erp_loc_a101 AS s ON s.cid = b.normalized_id
        WHERE b.normalized_id IS NULL OR s.cid IS NULL
    ) AS issues;
END;

-- 39 | Locations | No unique CRM customer match
IF @detail_check IN (-1, 39)
BEGIN
    SELECT 39 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_loc_a101 AS s
        WHERE (SELECT COUNT_BIG(*) FROM silver.crm_cust_info AS c
               WHERE c.cst_key = s.cid) <> 1
    ) AS issues;
END;

-- 40 | Locations | Hyphen or outer spaces in ID
IF @detail_check IN (-1, 40)
BEGIN
    SELECT 40 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_loc_a101 AS s
        WHERE cid LIKE '%-%' OR DATALENGTH(cid) <> DATALENGTH(TRIM(cid))
    ) AS issues;
END;

-- 41 | Locations | Blank, padded or abbreviated country
IF @detail_check IN (-1, 41)
BEGIN
    SELECT 41 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_loc_a101 AS s
        WHERE NULLIF(TRIM(cntry), '') IS NULL OR UPPER(TRIM(cntry)) IN ('DE','US','USA')
           OR DATALENGTH(cntry) <> DATALENGTH(TRIM(cntry))
    ) AS issues;
END;

-- 42 | Locations | Country differs from source mapping
IF @detail_check IN (-1, 42)
BEGIN
    SELECT 42 AS quality_check_id, issues.*
    FROM (
        SELECT s.cid, b.cntry AS raw_country, s.cntry AS silver_country
        FROM silver.erp_loc_a101 AS s
        JOIN (SELECT TRIM(REPLACE(cid, '-', '')) AS customer_id, cntry FROM bronze.erp_loc_a101) AS b
          ON s.cid = b.customer_id
        WHERE s.cntry COLLATE Latin1_General_100_BIN2 <>
              CASE WHEN NULLIF(TRIM(b.cntry), '') IS NULL THEN N'n/a'
                   WHEN UPPER(TRIM(b.cntry)) IN ('DE','GERMANY') THEN N'Germany'
                   WHEN UPPER(TRIM(b.cntry)) IN ('US','USA','UNITED STATES') THEN N'United States'
                   ELSE TRIM(b.cntry) END
    ) AS issues;
END;

-- 43 | Categories | Empty or mismatched load
IF @detail_check IN (-1, 43)
BEGIN
    SELECT 43 AS quality_check_id, issues.*
    FROM (
        SELECT b.source_rows, s.target_rows
        FROM (SELECT COUNT_BIG(*) AS source_rows FROM bronze.erp_px_cat_g1v2) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS target_rows FROM silver.erp_px_cat_g1v2) AS s
        WHERE b.source_rows = 0 OR b.source_rows <> s.target_rows
    ) AS issues;
END;

-- 44 | Categories | Missing or repeated ID
IF @detail_check IN (-1, 44)
BEGIN
    SELECT 44 AS quality_check_id, issues.*
    FROM (
        SELECT id, COUNT_BIG(*) AS copies FROM silver.erp_px_cat_g1v2
        GROUP BY id HAVING NULLIF(TRIM(id), '') IS NULL OR COUNT_BIG(*) > 1
    ) AS issues;
END;

-- 45 | Categories | Normalized ID set differs from Bronze
IF @detail_check IN (-1, 45)
BEGIN
    SELECT 45 AS quality_check_id, issues.*
    FROM (
        SELECT b.normalized_id, s.id AS silver_id
        FROM (SELECT DISTINCT NULLIF(UPPER(TRIM(id)), '') AS normalized_id
              FROM bronze.erp_px_cat_g1v2) AS b
        FULL OUTER JOIN silver.erp_px_cat_g1v2 AS s ON s.id = b.normalized_id
        WHERE b.normalized_id IS NULL OR s.id IS NULL
    ) AS issues;
END;

-- 46 | Categories | Missing or padded labels
IF @detail_check IN (-1, 46)
BEGIN
    SELECT 46 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_px_cat_g1v2 AS s
        WHERE NULLIF(TRIM(cat), '') IS NULL OR NULLIF(TRIM(subcat), '') IS NULL
           OR DATALENGTH(cat) <> DATALENGTH(TRIM(cat))
           OR DATALENGTH(subcat) <> DATALENGTH(TRIM(subcat))
    ) AS issues;
END;

-- 47 | Categories | Category ID casing or spaces
IF @detail_check IN (-1, 47)
BEGIN
    SELECT 47 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_px_cat_g1v2 AS s
        WHERE id COLLATE Latin1_General_100_BIN2 <> UPPER(id)
           OR DATALENGTH(id) <> DATALENGTH(TRIM(id))
    ) AS issues;
END;

-- 48 | Categories | Invalid maintenance flag
IF @detail_check IN (-1, 48)
BEGIN
    SELECT 48 AS quality_check_id, issues.*
    FROM (
        SELECT s.* FROM silver.erp_px_cat_g1v2 AS s
        WHERE maintenance IS NULL OR maintenance COLLATE Latin1_General_100_BIN2 NOT IN ('Yes','No')
           OR DATALENGTH(maintenance) <> DATALENGTH(TRIM(maintenance))
    ) AS issues;
END;

-- 49 | Categories | No unique Silver category for product
IF @detail_check IN (-1, 49)
BEGIN
    SELECT 49 AS quality_check_id, issues.*
    FROM (
        SELECT p.prd_id, p.cat_id, p.prd_key FROM silver.crm_prd_info AS p
        WHERE (SELECT COUNT_BIG(*) FROM silver.erp_px_cat_g1v2 AS e
               WHERE e.id = p.cat_id) <> 1
    ) AS issues;
END;

GO
