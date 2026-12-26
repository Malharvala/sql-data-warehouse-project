/*
  DataWarehouse | Silver full refresh | SQL Server 2017+ / SSMS
  Install this whole file once. It defines the procedure without executing it.
  Preview: EXEC silver.load_silver @preview = 1;
  Refresh: EXEC silver.load_silver;
  Assumes the six Bronze and Silver tables already exist and Silver has
  a default for dwh_create_date. Run after the Bronze load has finished.
  Preview uses tempdb and reports staged counts. It does not test target writes.
  Metrics are returned to SSMS, not persisted. Timers include statement overhead.
  A review count is informational. Separate checks may count the same row.
  A failed validation or write rolls back the whole refresh.
*/
USE DataWarehouse;
GO
CREATE OR ALTER PROCEDURE silver.load_silver
    @preview BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) = 2
        THROW 51000, 'Use a new session with implicit transactions OFF.', 1;
    IF @preview IS NULL
        THROW 51001, 'Choose 1 for preview or 0 for refresh.', 1;
    SET XACT_ABORT ON;

    DECLARE @started DATETIME2(7) = SYSDATETIME(), @t DATETIME2(7),
            @ended DATETIME2(7), @today DATE = CAST(GETDATE() AS DATE),
            @step NVARCHAR(100) = N'Acquire load lock', @lock INT,
            @expected BIGINT, @actual BIGINT;

    DECLARE @metrics TABLE (
        seq INT PRIMARY KEY, table_name SYSNAME, expected_rows BIGINT,
        staged_rows BIGINT, inserted_rows BIGINT, stage_ms BIGINT, write_ms BIGINT
    );
    DECLARE @review TABLE (issue NVARCHAR(120), affected_rows BIGINT);

    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC @lock = sys.sp_getapplock
            @Resource = N'DataWarehouse.silver.load_silver',
            @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @lock < 0
            THROW 51002, 'Another Silver run is active or the lock failed.', 1;

        -- 1. crm_cust_info
        SET @step = N'Stage crm_cust_info';
        SET @t = SYSDATETIME();
        SELECT @expected = COUNT_BIG(DISTINCT cst_id) FROM bronze.crm_cust_info WITH (HOLDLOCK);
        IF @expected = 0
            THROW 51003, 'No eligible source rows.', 1;
        -- Latest non-null ID wins. Secondary ordering resolves same-date ties.
        ;WITH ranked AS (
            SELECT *, ROW_NUMBER() OVER (
                PARTITION BY cst_id ORDER BY cst_create_date DESC, cst_key,
                cst_firstname, cst_lastname, cst_marital_status, cst_gndr
            ) AS rn
            FROM bronze.crm_cust_info WHERE cst_id IS NOT NULL
        )
        SELECT cst_id, TRIM(cst_key) AS cst_key, TRIM(cst_firstname) AS cst_firstname,
               TRIM(cst_lastname) AS cst_lastname,
               CASE UPPER(TRIM(cst_marital_status))
                    WHEN 'M' THEN 'Married' WHEN 'S' THEN 'Single' ELSE 'n/a'
               END AS cst_marital_status,
               CASE UPPER(TRIM(cst_gndr))
                    WHEN 'M' THEN 'Male' WHEN 'F' THEN 'Female' ELSE 'n/a'
               END AS cst_gndr, cst_create_date
        INTO #cust FROM ranked WHERE rn = 1;

        INSERT @review SELECT N'Customer rows excluded (missing ID or extra versions)',
            COUNT_BIG(*) - @expected FROM bronze.crm_cust_info;
        INSERT @review SELECT N'CRM customers with missing business key', COUNT_BIG(*)
        FROM #cust WHERE NULLIF(cst_key, '') IS NULL;
        SELECT @actual = COUNT_BIG(*) FROM #cust;
        IF @actual <> @expected
            THROW 51004, 'Staged count differs from expected count.', 1;
        INSERT @metrics VALUES (1, N'crm_cust_info', @expected, @actual, NULL,
            DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()), NULL);

        -- 2. crm_prd_info
        SET @step = N'Stage crm_prd_info';
        SET @t = SYSDATETIME();
        SELECT @expected = COUNT_BIG(*) FROM bronze.crm_prd_info WITH (HOLDLOCK);
        IF @expected = 0
            THROW 51003, 'No eligible source rows.', 1;
        -- Each product version ends the day before the next begins.
        IF EXISTS (SELECT prd_id FROM bronze.crm_prd_info GROUP BY prd_id
                   HAVING prd_id IS NULL OR COUNT_BIG(*) > 1)
            THROW 51101, 'Missing or repeated product ID.', 1;
        IF EXISTS (SELECT 1 FROM bronze.crm_prd_info WHERE prd_key IS NULL
                   OR TRIM(prd_key) NOT LIKE '__-__-_%' OR prd_start_dt IS NULL)
            THROW 51102, 'Malformed product key or missing start date.', 1;
        IF EXISTS (SELECT 1 FROM bronze.crm_prd_info GROUP BY TRIM(prd_key), prd_start_dt
                   HAVING COUNT_BIG(*) > 1)
            THROW 51103, 'Duplicate product version start dates.', 1;

        SELECT prd_id, REPLACE(LEFT(TRIM(prd_key), 5), '-', '_') AS cat_id,
               SUBSTRING(TRIM(prd_key), 7, 50) AS prd_key, TRIM(prd_nm) AS prd_nm,
               prd_cost, CASE UPPER(TRIM(prd_line))
                   WHEN 'M' THEN 'Mountain' WHEN 'R' THEN 'Road'
                   WHEN 'S' THEN 'Other Sales' WHEN 'T' THEN 'Touring' ELSE 'n/a'
               END AS prd_line, prd_start_dt,
               DATEADD(DAY, -1, LEAD(prd_start_dt) OVER (
                   PARTITION BY TRIM(prd_key) ORDER BY prd_start_dt
               )) AS prd_end_dt
        INTO #prod FROM bronze.crm_prd_info;

        IF EXISTS (SELECT 1 FROM #prod WHERE prd_end_dt < prd_start_dt)
            THROW 51104, 'Invalid product validity range.', 1;
        INSERT @review SELECT N'Missing or negative product costs', COUNT_BIG(*)
        FROM #prod WHERE prd_cost IS NULL OR prd_cost < 0;
        SELECT @actual = COUNT_BIG(*) FROM #prod;
        IF @actual <> @expected
            THROW 51004, 'Staged count differs from expected count.', 1;
        INSERT @metrics VALUES (2, N'crm_prd_info', @expected, @actual, NULL,
            DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()), NULL);

        -- 3. crm_sales_details
        SET @step = N'Stage crm_sales_details';
        SET @t = SYSDATETIME();
        SELECT @expected = COUNT_BIG(*) FROM bronze.crm_sales_details WITH (HOLDLOCK);
        IF @expected = 0
            THROW 51003, 'No eligible source rows.', 1;
        -- Gross sales, whole units and prices, no discounts or returns.
        -- Derive price only if division is exact. Keep unresolved values visible.
        ;WITH prices AS (
            SELECT *, CASE WHEN sls_price > 0 THEN sls_price
                WHEN sls_sales > 0 AND sls_quantity > 0
                    AND CAST(sls_sales AS BIGINT) % NULLIF(sls_quantity, 0) = 0
                THEN CAST(sls_sales AS BIGINT) / NULLIF(sls_quantity, 0) END AS price
            FROM bronze.crm_sales_details
        )
        SELECT TRIM(sls_ord_num) AS sls_ord_num, TRIM(sls_prd_key) AS sls_prd_key,
               sls_cust_id,
               CASE WHEN sls_order_dt BETWEEN 10000101 AND 99991231
                    THEN TRY_CONVERT(DATE, CONVERT(VARCHAR(11), sls_order_dt), 112)
               END AS sls_order_dt,
               CASE WHEN sls_ship_dt BETWEEN 10000101 AND 99991231
                    THEN TRY_CONVERT(DATE, CONVERT(VARCHAR(11), sls_ship_dt), 112)
               END AS sls_ship_dt,
               CASE WHEN sls_due_dt BETWEEN 10000101 AND 99991231
                    THEN TRY_CONVERT(DATE, CONVERT(VARCHAR(11), sls_due_dt), 112)
               END AS sls_due_dt,
               CASE WHEN sls_quantity > 0 AND price > 0
                    THEN CONVERT(INT, CAST(sls_quantity AS BIGINT) * price)
                    WHEN sls_sales > 0 THEN sls_sales END AS sls_sales,
               sls_quantity, CONVERT(INT, price) AS sls_price
        INTO #sales FROM prices;

        INSERT @review SELECT N'Sales rows with missing or inconsistent dates', COUNT_BIG(*)
        FROM #sales WHERE sls_order_dt IS NULL OR sls_due_dt IS NULL OR sls_ship_dt IS NULL
            OR sls_order_dt > sls_ship_dt OR sls_order_dt > sls_due_dt;
        INSERT @review SELECT N'Unresolved sales amounts, prices or quantities', COUNT_BIG(*)
        FROM #sales WHERE sls_price IS NULL OR sls_sales IS NULL
            OR sls_quantity IS NULL OR sls_quantity <= 0;
        INSERT @review SELECT N'Sales rows with no CRM customer', COUNT_BIG(*) FROM #sales s
        WHERE NOT EXISTS (SELECT 1 FROM #cust c WHERE c.cst_id = s.sls_cust_id);
        INSERT @review SELECT N'Sales rows with no product key match', COUNT_BIG(*) FROM #sales s
        WHERE NOT EXISTS (SELECT 1 FROM #prod p WHERE p.prd_key = s.sls_prd_key);
        SELECT @actual = COUNT_BIG(*) FROM #sales;
        IF @actual <> @expected
            THROW 51004, 'Staged count differs from expected count.', 1;
        INSERT @metrics VALUES (3, N'crm_sales_details', @expected, @actual, NULL,
            DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()), NULL);

        -- 4. erp_cust_az12
        SET @step = N'Stage erp_cust_az12';
        SET @t = SYSDATETIME();
        SELECT @expected = COUNT_BIG(*) FROM bronze.erp_cust_az12 WITH (HOLDLOCK);
        IF @expected = 0
            THROW 51003, 'No eligible source rows.', 1;
        SELECT NULLIF(TRIM(CASE WHEN UPPER(LEFT(TRIM(cid),3)) = 'NAS'
                    THEN SUBSTRING(TRIM(cid),4,50) ELSE TRIM(cid) END), '') AS cid,
               CASE WHEN bdate <= @today THEN bdate END AS bdate,
               CASE WHEN UPPER(TRIM(gen)) IN ('M','MALE') THEN 'Male'
                    WHEN UPPER(TRIM(gen)) IN ('F','FEMALE') THEN 'Female'
                    ELSE 'n/a' END AS gen
        INTO #demo FROM bronze.erp_cust_az12;
        INSERT @review SELECT N'Unknown birth date or gender', COUNT_BIG(*) FROM #demo
        WHERE bdate IS NULL OR gen = 'n/a';
        IF EXISTS (SELECT cid FROM #demo GROUP BY cid HAVING cid IS NULL OR COUNT_BIG(*) > 1)
            THROW 51201, 'Missing or repeated normalized ERP customer key.', 1;
        IF EXISTS (SELECT e.cid FROM #demo e JOIN #cust c ON c.cst_key = e.cid
                   GROUP BY e.cid HAVING COUNT_BIG(*) > 1)
            THROW 51202, 'Ambiguous CRM customer key.', 1;
        IF NOT EXISTS (SELECT 1 FROM #demo e JOIN #cust c ON c.cst_key = e.cid)
            THROW 51203, 'No ERP customer keys match CRM.', 1;
        INSERT @review SELECT N'erp_cust_az12 rows with no CRM match', COUNT_BIG(*) FROM #demo e
        WHERE NOT EXISTS (SELECT 1 FROM #cust c WHERE c.cst_key = e.cid);
        SELECT @actual = COUNT_BIG(*) FROM #demo;
        IF @actual <> @expected
            THROW 51004, 'Staged count differs from expected count.', 1;
        INSERT @metrics VALUES (4, N'erp_cust_az12', @expected, @actual, NULL,
            DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()), NULL);

        -- 5. erp_loc_a101
        SET @step = N'Stage erp_loc_a101';
        SET @t = SYSDATETIME();
        SELECT @expected = COUNT_BIG(*) FROM bronze.erp_loc_a101 WITH (HOLDLOCK);
        IF @expected = 0
            THROW 51003, 'No eligible source rows.', 1;
        SELECT NULLIF(TRIM(REPLACE(cid, '-', '')), '') AS cid,
               CASE WHEN NULLIF(TRIM(cntry), '') IS NULL THEN N'n/a'
                    WHEN UPPER(TRIM(cntry)) IN ('DE','GERMANY') THEN N'Germany'
                    WHEN UPPER(TRIM(cntry)) IN ('US','USA','UNITED STATES') THEN N'United States'
                    ELSE TRIM(cntry) END AS cntry
        INTO #loc FROM bronze.erp_loc_a101;
        INSERT @review SELECT N'Unknown location country', COUNT_BIG(*) FROM #loc WHERE cntry = 'n/a';
        IF EXISTS (SELECT cid FROM #loc GROUP BY cid HAVING cid IS NULL OR COUNT_BIG(*) > 1)
            THROW 51201, 'Missing or repeated normalized ERP customer key.', 1;
        IF EXISTS (SELECT e.cid FROM #loc e JOIN #cust c ON c.cst_key = e.cid
                   GROUP BY e.cid HAVING COUNT_BIG(*) > 1)
            THROW 51202, 'Ambiguous CRM customer key.', 1;
        IF NOT EXISTS (SELECT 1 FROM #loc e JOIN #cust c ON c.cst_key = e.cid)
            THROW 51203, 'No ERP customer keys match CRM.', 1;
        INSERT @review SELECT N'erp_loc_a101 rows with no CRM match', COUNT_BIG(*) FROM #loc e
        WHERE NOT EXISTS (SELECT 1 FROM #cust c WHERE c.cst_key = e.cid);
        SELECT @actual = COUNT_BIG(*) FROM #loc;
        IF @actual <> @expected
            THROW 51004, 'Staged count differs from expected count.', 1;
        INSERT @metrics VALUES (5, N'erp_loc_a101', @expected, @actual, NULL,
            DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()), NULL);

        -- 6. erp_px_cat_g1v2
        SET @step = N'Stage erp_px_cat_g1v2';
        SET @t = SYSDATETIME();
        SELECT @expected = COUNT_BIG(*) FROM bronze.erp_px_cat_g1v2 WITH (HOLDLOCK);
        IF @expected = 0
            THROW 51003, 'No eligible source rows.', 1;
        SELECT NULLIF(UPPER(TRIM(id)), '') AS id, NULLIF(TRIM(cat), '') AS cat,
               NULLIF(TRIM(subcat), '') AS subcat,
               CASE WHEN UPPER(TRIM(maintenance)) IN ('Y','YES') THEN 'Yes'
                    WHEN UPPER(TRIM(maintenance)) IN ('N','NO') THEN 'No' END AS maintenance
        INTO #cat FROM bronze.erp_px_cat_g1v2;

        IF EXISTS (SELECT 1 FROM #cat WHERE id IS NULL OR cat IS NULL
                   OR subcat IS NULL OR maintenance IS NULL)
            THROW 51301, 'Missing category values or unknown maintenance label.', 1;
        IF EXISTS (SELECT id FROM #cat GROUP BY id HAVING COUNT_BIG(*) > 1)
            THROW 51302, 'Duplicate ERP category ID.', 1;
        INSERT @review SELECT N'Product versions with no ERP category', COUNT_BIG(*) FROM #prod p
        WHERE NOT EXISTS (SELECT 1 FROM #cat e WHERE e.id = UPPER(TRIM(p.cat_id)));
        SELECT @actual = COUNT_BIG(*) FROM #cat;
        IF @actual <> @expected
            THROW 51004, 'Staged count differs from expected count.', 1;
        INSERT @metrics VALUES (6, N'erp_px_cat_g1v2', @expected, @actual, NULL,
            DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()), NULL);

        -- Only write after all six staging checks succeed.
        IF @preview = 0
        BEGIN
            SET @step = N'Write crm_cust_info';
            SET @t = SYSDATETIME();
            TRUNCATE TABLE silver.crm_cust_info;
            INSERT INTO silver.crm_cust_info
                (cst_id, cst_key, cst_firstname, cst_lastname, cst_marital_status, cst_gndr, cst_create_date)
            SELECT cst_id, cst_key, cst_firstname, cst_lastname, cst_marital_status, cst_gndr, cst_create_date
            FROM #cust;
            SET @actual = ROWCOUNT_BIG();
            IF @actual <> (SELECT staged_rows FROM @metrics WHERE seq = 1)
               OR @actual <> (SELECT COUNT_BIG(*) FROM silver.crm_cust_info)
                THROW 51005, 'Silver count differs from staged count.', 1;
            UPDATE @metrics SET inserted_rows = @actual,
                write_ms = DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()) WHERE seq = 1;

            SET @step = N'Write crm_prd_info';
            SET @t = SYSDATETIME();
            TRUNCATE TABLE silver.crm_prd_info;
            INSERT INTO silver.crm_prd_info
                (prd_id, cat_id, prd_key, prd_nm, prd_cost, prd_line, prd_start_dt, prd_end_dt)
            SELECT prd_id, cat_id, prd_key, prd_nm, prd_cost, prd_line, prd_start_dt, prd_end_dt
            FROM #prod;
            SET @actual = ROWCOUNT_BIG();
            IF @actual <> (SELECT staged_rows FROM @metrics WHERE seq = 2)
               OR @actual <> (SELECT COUNT_BIG(*) FROM silver.crm_prd_info)
                THROW 51005, 'Silver count differs from staged count.', 1;
            UPDATE @metrics SET inserted_rows = @actual,
                write_ms = DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()) WHERE seq = 2;

            SET @step = N'Write crm_sales_details';
            SET @t = SYSDATETIME();
            TRUNCATE TABLE silver.crm_sales_details;
            INSERT INTO silver.crm_sales_details
                (sls_ord_num, sls_prd_key, sls_cust_id, sls_order_dt, sls_ship_dt, sls_due_dt, sls_sales, sls_quantity, sls_price)
            SELECT sls_ord_num, sls_prd_key, sls_cust_id, sls_order_dt, sls_ship_dt, sls_due_dt, sls_sales, sls_quantity, sls_price
            FROM #sales;
            SET @actual = ROWCOUNT_BIG();
            IF @actual <> (SELECT staged_rows FROM @metrics WHERE seq = 3)
               OR @actual <> (SELECT COUNT_BIG(*) FROM silver.crm_sales_details)
                THROW 51005, 'Silver count differs from staged count.', 1;
            UPDATE @metrics SET inserted_rows = @actual,
                write_ms = DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()) WHERE seq = 3;

            SET @step = N'Write erp_cust_az12';
            SET @t = SYSDATETIME();
            TRUNCATE TABLE silver.erp_cust_az12;
            INSERT INTO silver.erp_cust_az12
                (cid, bdate, gen)
            SELECT cid, bdate, gen
            FROM #demo;
            SET @actual = ROWCOUNT_BIG();
            IF @actual <> (SELECT staged_rows FROM @metrics WHERE seq = 4)
               OR @actual <> (SELECT COUNT_BIG(*) FROM silver.erp_cust_az12)
                THROW 51005, 'Silver count differs from staged count.', 1;
            UPDATE @metrics SET inserted_rows = @actual,
                write_ms = DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()) WHERE seq = 4;

            SET @step = N'Write erp_loc_a101';
            SET @t = SYSDATETIME();
            TRUNCATE TABLE silver.erp_loc_a101;
            INSERT INTO silver.erp_loc_a101
                (cid, cntry)
            SELECT cid, cntry
            FROM #loc;
            SET @actual = ROWCOUNT_BIG();
            IF @actual <> (SELECT staged_rows FROM @metrics WHERE seq = 5)
               OR @actual <> (SELECT COUNT_BIG(*) FROM silver.erp_loc_a101)
                THROW 51005, 'Silver count differs from staged count.', 1;
            UPDATE @metrics SET inserted_rows = @actual,
                write_ms = DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()) WHERE seq = 5;

            SET @step = N'Write erp_px_cat_g1v2';
            SET @t = SYSDATETIME();
            TRUNCATE TABLE silver.erp_px_cat_g1v2;
            INSERT INTO silver.erp_px_cat_g1v2
                (id, cat, subcat, maintenance)
            SELECT id, cat, subcat, maintenance
            FROM #cat;
            SET @actual = ROWCOUNT_BIG();
            IF @actual <> (SELECT staged_rows FROM @metrics WHERE seq = 6)
               OR @actual <> (SELECT COUNT_BIG(*) FROM silver.erp_px_cat_g1v2)
                THROW 51005, 'Silver count differs from staged count.', 1;
            UPDATE @metrics SET inserted_rows = @actual,
                write_ms = DATEDIFF_BIG(MILLISECOND, @t, SYSDATETIME()) WHERE seq = 6;

        END;

        SET @step = N'Commit';
        COMMIT TRANSACTION;
        SET @ended = SYSDATETIME();
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        PRINT CONCAT('Failed at ', @step, ' after ',
                     DATEDIFF_BIG(MILLISECOND, @started, SYSDATETIME()), ' ms');
        THROW;
    END CATCH;

    SELECT CASE WHEN @preview = 1 THEN 'PREVIEW' ELSE 'COMMITTED' END AS run_status,
           @started AS batch_start, @ended AS batch_end,
           DATEDIFF_BIG(MILLISECOND, @started, @ended) AS batch_ms,
           CAST(DATEDIFF_BIG(MILLISECOND, @started, @ended) / 1000.0
                AS DECIMAL(18,3)) AS batch_seconds,
           SUM(staged_rows) AS total_staged, SUM(inserted_rows) AS total_inserted
    FROM @metrics;

    SELECT table_name, expected_rows, staged_rows, inserted_rows,
           stage_ms, write_ms, stage_ms + COALESCE(write_ms, 0) AS table_ms
    FROM @metrics ORDER BY seq;

    SELECT issue, affected_rows FROM @review ORDER BY affected_rows DESC, issue;
END;
GO
