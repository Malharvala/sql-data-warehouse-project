/*
  Silver CRM quality checks | SQL Server | Malhar Vala
  Run the whole file in SSMS after loading all three Silver CRM tables.
  Read-only. Requires the Bronze CRM tables and bronze.erp_px_cat_g1v2.
  Set @show_details to 0 to skip detailed exception grids.

  1. Summary counts are rows or groups returned by each check, not unique errors.
     A load mismatch returns one finding. See the expected and actual totals below.
  2. Reconcile sales totals. Corrections may change revenue. SUM ignores NULLs.
  3. Detail grids follow the same numbered order. Empty grids mean no findings.

  Assumptions: latest dated customer, continuous product history with inclusive
  end dates, one open version per category/key, positive gross sales without
  discounts or returns. Missing costs may be intentional. Review findings before
  changing data. A repeated order number can represent legitimate order lines.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
DECLARE @show_details BIT = 1;

SELECT check_id, entity, check_name, findings,
       CASE WHEN findings = 0 THEN 'PASS' ELSE 'REVIEW' END AS result
FROM (
    SELECT 1 AS check_id, 'Customer' AS entity, 'Empty or mismatched load' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT b.expected_rows, s.actual_rows
        FROM (SELECT COUNT_BIG(DISTINCT cst_id) AS expected_rows FROM bronze.crm_cust_info) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_cust_info) AS s
        WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
    ) AS issues
    UNION ALL
    SELECT 2 AS check_id, 'Customer' AS entity, 'Null or repeated ID' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT cst_id, COUNT_BIG(*) AS copies
        FROM silver.crm_cust_info
        GROUP BY cst_id
        HAVING cst_id IS NULL OR COUNT_BIG(*) > 1
    ) AS issues
    UNION ALL
    SELECT 3 AS check_id, 'Customer' AS entity, 'Missing or unexpected IDs' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT b.cst_id AS bronze_id, s.cst_id AS silver_id
        FROM (SELECT DISTINCT cst_id FROM bronze.crm_cust_info WHERE cst_id IS NOT NULL) AS b
        FULL OUTER JOIN silver.crm_cust_info AS s ON s.cst_id = b.cst_id
        WHERE b.cst_id IS NULL OR s.cst_id IS NULL
    ) AS issues
    UNION ALL
    SELECT 4 AS check_id, 'Customer' AS entity, 'Missing business key' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_cust_info AS s
        WHERE NULLIF(TRIM(cst_key), N'') IS NULL
    ) AS issues
    UNION ALL
    SELECT 5 AS check_id, 'Customer' AS entity, 'Repeated business key' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT cst_key, COUNT_BIG(*) AS copies
        FROM silver.crm_cust_info
        GROUP BY cst_key HAVING COUNT_BIG(*) > 1
    ) AS issues
    UNION ALL
    SELECT 6 AS check_id, 'Customer' AS entity, 'Outer spaces' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_cust_info AS s
        WHERE DATALENGTH(cst_key) <> DATALENGTH(TRIM(cst_key))
           OR DATALENGTH(cst_firstname) <> DATALENGTH(TRIM(cst_firstname))
           OR DATALENGTH(cst_lastname) <> DATALENGTH(TRIM(cst_lastname))
           OR DATALENGTH(cst_gndr) <> DATALENGTH(TRIM(cst_gndr))
           OR DATALENGTH(cst_marital_status) <> DATALENGTH(TRIM(cst_marital_status))
    ) AS issues
    UNION ALL
    SELECT 7 AS check_id, 'Customer' AS entity, 'Unexpected gender or marital status' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_cust_info AS s
        WHERE cst_gndr IS NULL OR cst_gndr COLLATE Latin1_General_100_BIN2 NOT IN ('Male','Female','n/a')
           OR cst_marital_status IS NULL
           OR cst_marital_status COLLATE Latin1_General_100_BIN2 NOT IN ('Married','Single','n/a')
    ) AS issues
    UNION ALL
    SELECT 8 AS check_id, 'Customer' AS entity, 'Latest creation date not retained' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.cst_id, s.cst_create_date, b.latest_date
        FROM silver.crm_cust_info AS s
        JOIN (SELECT cst_id, MAX(cst_create_date) AS latest_date
              FROM bronze.crm_cust_info GROUP BY cst_id) AS b ON s.cst_id = b.cst_id
        WHERE s.cst_create_date <> b.latest_date
           OR (s.cst_create_date IS NULL AND b.latest_date IS NOT NULL)
           OR (s.cst_create_date IS NOT NULL AND b.latest_date IS NULL)
    ) AS issues
    UNION ALL
    SELECT 9 AS check_id, 'Product' AS entity, 'Empty or mismatched load' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT b.expected_rows, s.actual_rows
        FROM (SELECT COUNT_BIG(*) AS expected_rows FROM bronze.crm_prd_info) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_prd_info) AS s
        WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
    ) AS issues
    UNION ALL
    SELECT 10 AS check_id, 'Product' AS entity, 'Null or repeated ID' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT prd_id, COUNT_BIG(*) AS copies
        FROM silver.crm_prd_info
        GROUP BY prd_id
        HAVING prd_id IS NULL OR COUNT_BIG(*) > 1
    ) AS issues
    UNION ALL
    SELECT 11 AS check_id, 'Product' AS entity, 'Missing or unexpected IDs' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT b.prd_id AS bronze_id, s.prd_id AS silver_id
        FROM (SELECT DISTINCT prd_id FROM bronze.crm_prd_info WHERE prd_id IS NOT NULL) AS b
        FULL OUTER JOIN silver.crm_prd_info AS s ON s.prd_id = b.prd_id
        WHERE b.prd_id IS NULL OR s.prd_id IS NULL
    ) AS issues
    UNION ALL
    SELECT 12 AS check_id, 'Product' AS entity, 'Missing category, key or name' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE NULLIF(TRIM(cat_id), N'') IS NULL OR NULLIF(TRIM(prd_key), N'') IS NULL OR NULLIF(TRIM(prd_nm), N'') IS NULL
    ) AS issues
    UNION ALL
    SELECT 13 AS check_id, 'Product' AS entity, 'Outer spaces' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE DATALENGTH(cat_id) <> DATALENGTH(TRIM(cat_id))
           OR DATALENGTH(prd_key) <> DATALENGTH(TRIM(prd_key))
           OR DATALENGTH(prd_nm) <> DATALENGTH(TRIM(prd_nm))
           OR DATALENGTH(prd_line) <> DATALENGTH(TRIM(prd_line))
    ) AS issues
    UNION ALL
    SELECT 14 AS check_id, 'Product' AS entity, 'Missing or negative cost' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE prd_cost IS NULL OR prd_cost < 0
    ) AS issues
    UNION ALL
    SELECT 15 AS check_id, 'Product' AS entity, 'Unexpected product line' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE prd_line IS NULL OR prd_line COLLATE Latin1_General_100_BIN2
            NOT IN ('Mountain','Road','Other Sales','Touring','n/a')
    ) AS issues
    UNION ALL
    SELECT 16 AS check_id, 'Product' AS entity, 'Category absent from ERP' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_prd_info AS s
        WHERE NOT EXISTS (SELECT 1 FROM bronze.erp_px_cat_g1v2 AS e
                          WHERE TRIM(e.id) = s.cat_id)
    ) AS issues
    UNION ALL
    SELECT 17 AS check_id, 'Product' AS entity, 'Incorrect product key split' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.prd_id, b.prd_key AS source_key, s.cat_id, s.prd_key
        FROM silver.crm_prd_info AS s
        JOIN bronze.crm_prd_info AS b ON b.prd_id = s.prd_id
        WHERE b.prd_key IS NULL OR TRIM(b.prd_key) NOT LIKE '__-__-_%'
           OR s.cat_id <> REPLACE(LEFT(TRIM(b.prd_key), 5), '-', '_')
           OR s.prd_key <> SUBSTRING(TRIM(b.prd_key), 7, 50)
    ) AS issues
    UNION ALL
    SELECT 18 AS check_id, 'Product' AS entity, 'Open versions per category and key' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT cat_id, prd_key, COUNT_BIG(CASE WHEN prd_end_dt IS NULL THEN 1 END) AS open_versions
        FROM silver.crm_prd_info
        GROUP BY cat_id, prd_key
        HAVING COUNT_BIG(CASE WHEN prd_end_dt IS NULL THEN 1 END) <> 1
    ) AS issues
    UNION ALL
    SELECT 19 AS check_id, 'Product' AS entity, 'Invalid or noncontiguous history' AS check_name,
           COUNT_BIG(*) AS findings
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
    ) AS issues
    UNION ALL
    SELECT 20 AS check_id, 'Sales' AS entity, 'Empty or mismatched load' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT b.expected_rows, s.actual_rows
        FROM (SELECT COUNT_BIG(*) AS expected_rows FROM bronze.crm_sales_details) AS b
        CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_sales_details) AS s
        WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows
    ) AS issues
    UNION ALL
    SELECT 21 AS check_id, 'Sales' AS entity, 'Missing order or product key' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE NULLIF(TRIM(sls_ord_num), N'') IS NULL OR NULLIF(TRIM(sls_prd_key), N'') IS NULL
    ) AS issues
    UNION ALL
    SELECT 22 AS check_id, 'Sales' AS entity, 'Outer spaces' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE DATALENGTH(sls_ord_num) <> DATALENGTH(TRIM(sls_ord_num))
           OR DATALENGTH(sls_prd_key) <> DATALENGTH(TRIM(sls_prd_key))
    ) AS issues
    UNION ALL
    SELECT 23 AS check_id, 'Sales' AS entity, 'Missing or inconsistent dates' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE sls_order_dt IS NULL OR sls_ship_dt IS NULL OR sls_due_dt IS NULL
           OR sls_order_dt > sls_ship_dt OR sls_order_dt > sls_due_dt
    ) AS issues
    UNION ALL
    SELECT 24 AS check_id, 'Sales' AS entity, 'Sales amount, price or quantity' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE sls_sales IS NULL OR sls_quantity IS NULL OR sls_price IS NULL
           OR sls_sales <= 0 OR sls_quantity <= 0 OR sls_price <= 0
           OR sls_sales <> CAST(sls_quantity AS BIGINT) * sls_price
    ) AS issues
    UNION ALL
    SELECT 25 AS check_id, 'Sales' AS entity, 'Customer absent from Silver' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE NOT EXISTS (SELECT 1 FROM silver.crm_cust_info AS c
                          WHERE c.cst_id = s.sls_cust_id)
    ) AS issues
    UNION ALL
    SELECT 26 AS check_id, 'Sales' AS entity, 'Product absent from Silver' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE NOT EXISTS (SELECT 1 FROM silver.crm_prd_info AS p
                          WHERE p.prd_key = s.sls_prd_key)
    ) AS issues
    UNION ALL
    SELECT 27 AS check_id, 'Sales' AS entity, 'Order date matches zero or multiple versions' AS check_name,
           COUNT_BIG(*) AS findings
    FROM (
        SELECT s.* FROM silver.crm_sales_details AS s
        WHERE sls_order_dt IS NOT NULL AND
              (SELECT COUNT_BIG(*) FROM silver.crm_prd_info AS p
               WHERE p.prd_key = s.sls_prd_key
                 AND s.sls_order_dt >= p.prd_start_dt
                 AND (p.prd_end_dt IS NULL OR s.sls_order_dt <= p.prd_end_dt)) <> 1
    ) AS issues
) AS results
ORDER BY check_id;

SELECT 'Bronze' AS layer, COUNT_BIG(*) AS line_count,
       SUM(CAST(sls_quantity AS BIGINT)) AS units,
       SUM(CAST(sls_sales AS BIGINT)) AS revenue,
       COUNT_BIG(*) - COUNT_BIG(sls_sales) AS missing_amounts
FROM bronze.crm_sales_details
UNION ALL
SELECT 'Silver', COUNT_BIG(*), SUM(CAST(sls_quantity AS BIGINT)),
       SUM(CAST(sls_sales AS BIGINT)), COUNT_BIG(*) - COUNT_BIG(sls_sales)
FROM silver.crm_sales_details;

IF @show_details = 1
BEGIN
    -- 01 | Customer | Empty or mismatched load
    SELECT b.expected_rows, s.actual_rows
    FROM (SELECT COUNT_BIG(DISTINCT cst_id) AS expected_rows FROM bronze.crm_cust_info) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_cust_info) AS s
    WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows;

    -- 02 | Customer | Null or repeated ID
    SELECT cst_id, COUNT_BIG(*) AS copies
    FROM silver.crm_cust_info
    GROUP BY cst_id
    HAVING cst_id IS NULL OR COUNT_BIG(*) > 1;

    -- 03 | Customer | Missing or unexpected IDs
    SELECT b.cst_id AS bronze_id, s.cst_id AS silver_id
    FROM (SELECT DISTINCT cst_id FROM bronze.crm_cust_info WHERE cst_id IS NOT NULL) AS b
    FULL OUTER JOIN silver.crm_cust_info AS s ON s.cst_id = b.cst_id
    WHERE b.cst_id IS NULL OR s.cst_id IS NULL;

    -- 04 | Customer | Missing business key
    SELECT s.* FROM silver.crm_cust_info AS s
    WHERE NULLIF(TRIM(cst_key), N'') IS NULL;

    -- 05 | Customer | Repeated business key
    SELECT cst_key, COUNT_BIG(*) AS copies
    FROM silver.crm_cust_info
    GROUP BY cst_key HAVING COUNT_BIG(*) > 1;

    -- 06 | Customer | Outer spaces
    SELECT s.* FROM silver.crm_cust_info AS s
    WHERE DATALENGTH(cst_key) <> DATALENGTH(TRIM(cst_key))
       OR DATALENGTH(cst_firstname) <> DATALENGTH(TRIM(cst_firstname))
       OR DATALENGTH(cst_lastname) <> DATALENGTH(TRIM(cst_lastname))
       OR DATALENGTH(cst_gndr) <> DATALENGTH(TRIM(cst_gndr))
       OR DATALENGTH(cst_marital_status) <> DATALENGTH(TRIM(cst_marital_status));

    -- 07 | Customer | Unexpected gender or marital status
    SELECT s.* FROM silver.crm_cust_info AS s
    WHERE cst_gndr IS NULL OR cst_gndr COLLATE Latin1_General_100_BIN2 NOT IN ('Male','Female','n/a')
       OR cst_marital_status IS NULL
       OR cst_marital_status COLLATE Latin1_General_100_BIN2 NOT IN ('Married','Single','n/a');

    -- 08 | Customer | Latest creation date not retained
    SELECT s.cst_id, s.cst_create_date, b.latest_date
    FROM silver.crm_cust_info AS s
    JOIN (SELECT cst_id, MAX(cst_create_date) AS latest_date
          FROM bronze.crm_cust_info GROUP BY cst_id) AS b ON s.cst_id = b.cst_id
    WHERE s.cst_create_date <> b.latest_date
       OR (s.cst_create_date IS NULL AND b.latest_date IS NOT NULL)
       OR (s.cst_create_date IS NOT NULL AND b.latest_date IS NULL);

    -- 09 | Product | Empty or mismatched load
    SELECT b.expected_rows, s.actual_rows
    FROM (SELECT COUNT_BIG(*) AS expected_rows FROM bronze.crm_prd_info) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_prd_info) AS s
    WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows;

    -- 10 | Product | Null or repeated ID
    SELECT prd_id, COUNT_BIG(*) AS copies
    FROM silver.crm_prd_info
    GROUP BY prd_id
    HAVING prd_id IS NULL OR COUNT_BIG(*) > 1;

    -- 11 | Product | Missing or unexpected IDs
    SELECT b.prd_id AS bronze_id, s.prd_id AS silver_id
    FROM (SELECT DISTINCT prd_id FROM bronze.crm_prd_info WHERE prd_id IS NOT NULL) AS b
    FULL OUTER JOIN silver.crm_prd_info AS s ON s.prd_id = b.prd_id
    WHERE b.prd_id IS NULL OR s.prd_id IS NULL;

    -- 12 | Product | Missing category, key or name
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE NULLIF(TRIM(cat_id), N'') IS NULL OR NULLIF(TRIM(prd_key), N'') IS NULL OR NULLIF(TRIM(prd_nm), N'') IS NULL;

    -- 13 | Product | Outer spaces
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE DATALENGTH(cat_id) <> DATALENGTH(TRIM(cat_id))
       OR DATALENGTH(prd_key) <> DATALENGTH(TRIM(prd_key))
       OR DATALENGTH(prd_nm) <> DATALENGTH(TRIM(prd_nm))
       OR DATALENGTH(prd_line) <> DATALENGTH(TRIM(prd_line));

    -- 14 | Product | Missing or negative cost
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE prd_cost IS NULL OR prd_cost < 0;

    -- 15 | Product | Unexpected product line
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE prd_line IS NULL OR prd_line COLLATE Latin1_General_100_BIN2
        NOT IN ('Mountain','Road','Other Sales','Touring','n/a');

    -- 16 | Product | Category absent from ERP
    SELECT s.* FROM silver.crm_prd_info AS s
    WHERE NOT EXISTS (SELECT 1 FROM bronze.erp_px_cat_g1v2 AS e
                      WHERE TRIM(e.id) = s.cat_id);

    -- 17 | Product | Incorrect product key split
    SELECT s.prd_id, b.prd_key AS source_key, s.cat_id, s.prd_key
    FROM silver.crm_prd_info AS s
    JOIN bronze.crm_prd_info AS b ON b.prd_id = s.prd_id
    WHERE b.prd_key IS NULL OR TRIM(b.prd_key) NOT LIKE '__-__-_%'
       OR s.cat_id <> REPLACE(LEFT(TRIM(b.prd_key), 5), '-', '_')
       OR s.prd_key <> SUBSTRING(TRIM(b.prd_key), 7, 50);

    -- 18 | Product | Open versions per category and key
    SELECT cat_id, prd_key, COUNT_BIG(CASE WHEN prd_end_dt IS NULL THEN 1 END) AS open_versions
    FROM silver.crm_prd_info
    GROUP BY cat_id, prd_key
    HAVING COUNT_BIG(CASE WHEN prd_end_dt IS NULL THEN 1 END) <> 1;

    -- 19 | Product | Invalid or noncontiguous history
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
           (prd_end_dt IS NULL OR DATEDIFF(DAY, prd_end_dt, next_start) <> 1));

    -- 20 | Sales | Empty or mismatched load
    SELECT b.expected_rows, s.actual_rows
    FROM (SELECT COUNT_BIG(*) AS expected_rows FROM bronze.crm_sales_details) AS b
    CROSS JOIN (SELECT COUNT_BIG(*) AS actual_rows FROM silver.crm_sales_details) AS s
    WHERE b.expected_rows = 0 OR b.expected_rows <> s.actual_rows;

    -- 21 | Sales | Missing order or product key
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE NULLIF(TRIM(sls_ord_num), N'') IS NULL OR NULLIF(TRIM(sls_prd_key), N'') IS NULL;

    -- 22 | Sales | Outer spaces
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE DATALENGTH(sls_ord_num) <> DATALENGTH(TRIM(sls_ord_num))
       OR DATALENGTH(sls_prd_key) <> DATALENGTH(TRIM(sls_prd_key));

    -- 23 | Sales | Missing or inconsistent dates
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE sls_order_dt IS NULL OR sls_ship_dt IS NULL OR sls_due_dt IS NULL
       OR sls_order_dt > sls_ship_dt OR sls_order_dt > sls_due_dt;

    -- 24 | Sales | Sales amount, price or quantity
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE sls_sales IS NULL OR sls_quantity IS NULL OR sls_price IS NULL
       OR sls_sales <= 0 OR sls_quantity <= 0 OR sls_price <= 0
       OR sls_sales <> CAST(sls_quantity AS BIGINT) * sls_price;

    -- 25 | Sales | Customer absent from Silver
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE NOT EXISTS (SELECT 1 FROM silver.crm_cust_info AS c
                      WHERE c.cst_id = s.sls_cust_id);

    -- 26 | Sales | Product absent from Silver
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE NOT EXISTS (SELECT 1 FROM silver.crm_prd_info AS p
                      WHERE p.prd_key = s.sls_prd_key);

    -- 27 | Sales | Order date matches zero or multiple versions
    SELECT s.* FROM silver.crm_sales_details AS s
    WHERE sls_order_dt IS NOT NULL AND
          (SELECT COUNT_BIG(*) FROM silver.crm_prd_info AS p
           WHERE p.prd_key = s.sls_prd_key
             AND s.sls_order_dt >= p.prd_start_dt
             AND (p.prd_end_dt IS NULL OR s.sls_order_dt <= p.prd_end_dt)) <> 1;
END;
GO
