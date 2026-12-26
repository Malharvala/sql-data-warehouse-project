/*
  CRM / ERP warehouse | Silver | Customer locations
  Run the entire file in SSMS. Default 0 previews only.
  Change @apply to 1 to refresh silver.erp_loc_a101 from Bronze.
  Assumes one location row per customer. No automatic deduplication.
  Requires silver.crm_cust_info and the existing Silver location table.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @apply BIT = 0;
DECLARE @started DATETIME2(7) = SYSDATETIME(), @expected BIGINT, @loaded BIGINT;

IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) = 2
    THROW 50200, 'Use a new session with implicit transactions off.', 1;

DROP TABLE IF EXISTS #loc_review;

-- Normalize only known country aliases. Preserve other trimmed labels.
;WITH cleaned AS (
    SELECT cid AS raw_cid, cntry AS raw_country,
           NULLIF(TRIM(REPLACE(cid, N'-', N'')), N'') AS cid,
           NULLIF(TRIM(cntry), N'') AS country
    FROM bronze.erp_loc_a101
), crm AS (
    -- Group first so a repeated CRM key cannot multiply location rows.
    SELECT TRIM(cst_key) AS crm_key, COUNT_BIG(*) AS matches
    FROM silver.crm_cust_info
    GROUP BY TRIM(cst_key)
)
SELECT l.raw_cid, l.cid, l.raw_country,
       CASE
           WHEN l.country IS NULL THEN N'n/a'
           WHEN UPPER(l.country) IN (N'DE', N'GERMANY') THEN N'Germany'
           WHEN UPPER(l.country) IN (N'US', N'USA', N'UNITED STATES')
               THEN N'United States'
           ELSE l.country
       END AS cntry,
       COUNT_BIG(*) OVER (PARTITION BY l.cid) AS location_rows,
       COALESCE(c.matches, 0) AS crm_matches
INTO #loc_review
FROM cleaned AS l
LEFT JOIN crm AS c ON c.crm_key = l.cid;

SET @expected = ROWCOUNT_BIG();

-- 1. Summary. Counts can overlap.
SELECT @expected AS source_rows,
       COUNT_BIG(CASE WHEN cid IS NULL THEN 1 END) AS missing_keys,
       COUNT_BIG(CASE WHEN cid IS NOT NULL AND location_rows > 1 THEN 1 END) AS repeated_key_rows,
       COUNT_BIG(CASE WHEN crm_matches = 0 THEN 1 END) AS unmatched_rows,
       COUNT_BIG(CASE WHEN crm_matches > 1 THEN 1 END) AS ambiguous_crm_rows,
       COUNT_BIG(CASE WHEN cntry = N'n/a' THEN 1 END) AS unknown_country_rows
FROM #loc_review;

-- 2. Review every country mapping and its frequency.
SELECT raw_country, cntry AS cleaned_country, COUNT_BIG(*) AS records
FROM #loc_review
GROUP BY raw_country, cntry ORDER BY cntry, raw_country;

-- 3. Compare original and cleaned customer keys.
SELECT TOP (20) raw_cid, cid, raw_country, cntry, crm_matches
FROM #loc_review ORDER BY cid, raw_cid;

-- 4. Inspect collisions and CRM exceptions before applying.
SELECT raw_cid, cid, raw_country, cntry, location_rows, crm_matches
FROM #loc_review
WHERE cid IS NULL OR location_rows > 1 OR crm_matches <> 1
ORDER BY cid, raw_cid;

IF @apply = 0
BEGIN
    PRINT 'Preview only. No warehouse records changed.';
    DROP TABLE #loc_review;
    RETURN;
END;

IF @expected = 0
    THROW 50201, 'Source is empty. Silver preserved.', 1;
IF EXISTS (SELECT 1 FROM #loc_review WHERE cid IS NULL OR location_rows > 1)
    THROW 50202, 'Missing or repeated location keys. Inspect grid 4.', 1;
IF EXISTS (SELECT 1 FROM #loc_review WHERE crm_matches > 1)
    THROW 50203, 'Ambiguous CRM customer keys. Inspect grid 4.', 1;
IF NOT EXISTS (SELECT 1 FROM #loc_review WHERE crm_matches = 1)
    THROW 50204, 'No matching CRM customers. Check the CRM load and keys.', 1;
IF EXISTS (SELECT 1 FROM #loc_review WHERE crm_matches = 0)
    PRINT 'Warning: unmatched ERP locations are retained. Review grid 4.';

BEGIN TRY
    BEGIN TRANSACTION;
    TRUNCATE TABLE silver.erp_loc_a101;

    -- The destination default supplies dwh_create_date.
    INSERT INTO silver.erp_loc_a101 (cid, cntry)
    SELECT cid, cntry FROM #loc_review;
    SET @loaded = ROWCOUNT_BIG();

    IF @loaded <> @expected OR
       (SELECT COUNT_BIG(*) FROM silver.erp_loc_a101) <> @expected
        THROW 50205, 'Location row count mismatch.', 1;

    IF EXISTS (
        SELECT 1 FROM silver.erp_loc_a101
        WHERE NULLIF(TRIM(cid), N'') IS NULL OR cid LIKE N'%-%'
           OR NULLIF(TRIM(cntry), N'') IS NULL
           OR UPPER(cntry) IN (N'DE', N'US', N'USA')
    )
        THROW 50206, 'Invalid location key or country after insert.', 1;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'COMMITTED' AS load_status, @loaded AS rows_loaded,
       DATEDIFF_BIG(MILLISECOND, @started, SYSDATETIME()) AS elapsed_ms;
DROP TABLE #loc_review;
GO
