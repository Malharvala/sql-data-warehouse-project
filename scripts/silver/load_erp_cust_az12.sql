/*
  Silver | ERP customer demographics | SQL Server / SSMS
  Run the complete file. Default 0 previews only. Set @apply = 1 to
  replace silver.erp_cust_az12 using a fresh snapshot of the Bronze rows.
  Requires silver.crm_cust_info and the existing Silver destination table.
  Assumption: one ERP demographics row per normalized customer key.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @apply BIT = 0;
DECLARE @started DATETIME2(7) = SYSDATETIME(),
        @today DATE = CAST(GETDATE() AS DATE),
        @expected BIGINT, @loaded BIGINT;

IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) = 2
    THROW 50100, 'Use a new query with implicit transactions off.', 1;

DROP TABLE IF EXISTS #az12_review;

-- Normalize the ERP key before matching it to the CRM business key.
-- Aggregate CRM first so repeated CRM keys cannot multiply the ERP rows.
;WITH source_rows AS (
    SELECT cid AS raw_cid, TRIM(cid) AS k, bdate AS raw_birth_date,
           gen AS raw_gender, UPPER(TRIM(gen)) AS g
    FROM bronze.erp_cust_az12
), normalized AS (
    SELECT raw_cid, raw_birth_date, raw_gender,
        NULLIF(TRIM(CASE WHEN UPPER(LEFT(k, 3)) = N'NAS'
                         THEN SUBSTRING(k, 4, 50) ELSE k END), N'') AS cid,
        CASE WHEN raw_birth_date > @today THEN NULL
             ELSE raw_birth_date END AS bdate,
        CASE WHEN g IN (N'M', N'MALE') THEN N'Male'
             WHEN g IN (N'F', N'FEMALE') THEN N'Female'
             ELSE N'n/a' END AS gen
    FROM source_rows
), crm AS (
    SELECT TRIM(cst_key) AS customer_key, COUNT_BIG(*) AS matches
    FROM silver.crm_cust_info
    GROUP BY TRIM(cst_key)
)
SELECT n.*, COUNT_BIG(*) OVER (PARTITION BY n.cid) AS erp_rows,
       COALESCE(c.matches, 0) AS crm_matches
INTO #az12_review
FROM normalized AS n
LEFT JOIN crm AS c ON c.customer_key = n.cid;

SELECT @expected = COUNT_BIG(*) FROM #az12_review;

-- Grid 1: counts of affected rows. Categories may overlap.
SELECT @expected AS source_rows,
    COUNT_BIG(CASE WHEN cid IS NULL THEN 1 END) AS missing_keys,
    COUNT_BIG(CASE WHEN cid IS NOT NULL AND erp_rows > 1 THEN 1 END) AS duplicate_key_rows,
    COUNT_BIG(CASE WHEN crm_matches = 0 THEN 1 END) AS unmatched_rows,
    COUNT_BIG(CASE WHEN crm_matches > 1 THEN 1 END) AS ambiguous_crm_rows,
    COUNT_BIG(CASE WHEN raw_birth_date > @today THEN 1 END) AS future_birth_dates,
    COUNT_BIG(CASE WHEN raw_birth_date IS NULL THEN 1 END) AS missing_birth_dates,
    COUNT_BIG(CASE WHEN gen = N'n/a' THEN 1 END) AS unknown_gender_rows
FROM #az12_review;

-- Grid 2: compare original and cleaned values.
SELECT TOP (20) raw_cid, cid, raw_birth_date, bdate, raw_gender, gen,
                erp_rows, crm_matches
FROM #az12_review ORDER BY cid, raw_cid;

-- Grid 3: inspect source labels before accepting the fallback mapping.
SELECT raw_gender, gen, COUNT_BIG(*) AS records
FROM #az12_review GROUP BY raw_gender, gen ORDER BY gen, raw_gender;

-- Grid 4: key exceptions. Unmatched customers remain available in Silver.
SELECT raw_cid, cid, erp_rows, crm_matches
FROM #az12_review
WHERE cid IS NULL OR erp_rows > 1 OR crm_matches <> 1
ORDER BY cid, raw_cid;

IF @apply = 0
BEGIN
    PRINT 'Preview only. No warehouse rows changed.';
    DROP TABLE #az12_review;
    RETURN;
END;

IF @expected = 0
    THROW 50101, 'No ERP rows. Existing Silver data preserved.', 1;
IF EXISTS (SELECT 1 FROM #az12_review WHERE cid IS NULL OR erp_rows > 1)
    THROW 50102, 'Review missing or repeated ERP keys in grid 4.', 1;
IF EXISTS (SELECT 1 FROM #az12_review WHERE crm_matches > 1)
    THROW 50103, 'A business key maps to multiple CRM rows. Review grid 4.', 1;
IF NOT EXISTS (SELECT 1 FROM #az12_review WHERE crm_matches = 1)
    THROW 50104, 'No CRM matches. Check CRM loading and key format.', 1;

BEGIN TRY
    BEGIN TRANSACTION;
    TRUNCATE TABLE silver.erp_cust_az12;

    -- dwh_create_date uses the destination default.
    INSERT INTO silver.erp_cust_az12 (cid, bdate, gen)
    SELECT cid, bdate, gen FROM #az12_review;
    SET @loaded = ROWCOUNT_BIG();

    IF @loaded <> @expected OR
       (SELECT COUNT_BIG(*) FROM silver.erp_cust_az12) <> @expected
        THROW 50105, 'ERP row count mismatch.', 1;

    IF EXISTS (SELECT 1 FROM silver.erp_cust_az12
               WHERE cid IS NULL OR bdate > @today OR gen IS NULL
                  OR gen NOT IN (N'Male', N'Female', N'n/a'))
        THROW 50106, 'Invalid Silver values detected.', 1;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'COMMITTED' AS load_status, @loaded AS rows_loaded,
       DATEDIFF_BIG(MILLISECOND, @started, SYSDATETIME()) AS elapsed_ms;
DROP TABLE #az12_review;
GO
