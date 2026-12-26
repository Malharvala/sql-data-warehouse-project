/*
  Silver | ERP product categories | SQL Server / SSMS
  Run the entire file. @apply = 0 previews changes. Set to 1 to replace
  silver.erp_px_cat_g1v2 with the current cleaned Bronze snapshot.
  Requires silver.crm_prd_info for the read-only category coverage check.
  Grain: one row per normalized ERP ID. Keep unknown maintenance labels for review.
*/
USE DataWarehouse;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @apply BIT = 0;
DECLARE @start DATETIME2(7) = SYSDATETIME(), @expected BIGINT,
        @loaded BIGINT, @unmatched BIGINT, @products BIGINT;

IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) = 2
    THROW 50300, 'Use a new query with implicit transactions off.', 1;

DROP TABLE IF EXISTS #category_review;
DROP TABLE IF EXISTS #unmatched_products;

-- 1. Clean once. Preview and insert use the same rows within this run.
;WITH cleaned AS (
    SELECT id AS raw_id, cat AS raw_cat, subcat AS raw_subcat,
           maintenance AS raw_maintenance,
           NULLIF(UPPER(TRIM(id)), N'') AS id,
           NULLIF(TRIM(cat), N'') AS cat,
           NULLIF(TRIM(subcat), N'') AS subcat,
           NULLIF(TRIM(maintenance), N'') AS flag
    FROM bronze.erp_px_cat_g1v2
)
SELECT raw_id, raw_cat, raw_subcat, raw_maintenance, id, cat, subcat,
       CASE UPPER(flag)
           WHEN N'YES' THEN N'Yes'
           WHEN N'Y'   THEN N'Yes'
           WHEN N'NO'  THEN N'No'
           WHEN N'N'   THEN N'No'
           ELSE flag
       END AS maintenance,
       COUNT_BIG(*) OVER (PARTITION BY id) AS id_count
INTO #category_review
FROM cleaned;

SET @expected = ROWCOUNT_BIG();

-- Count product versions, not just distinct product keys.
SELECT @products = COUNT_BIG(*) FROM silver.crm_prd_info;
SELECT p.cat_id, COUNT_BIG(*) AS product_versions
INTO #unmatched_products
FROM silver.crm_prd_info AS p
WHERE NOT EXISTS (
    SELECT 1 FROM #category_review AS e
    WHERE e.id = UPPER(TRIM(p.cat_id))
)
GROUP BY p.cat_id;
SELECT @unmatched = COALESCE(SUM(product_versions), 0) FROM #unmatched_products;

-- Grid 1: source and coverage totals. An empty CRM table cannot prove coverage.
SELECT @expected AS source_rows, @products AS crm_product_versions,
       @unmatched AS unmatched_versions,
       COUNT_BIG(CASE WHEN id IS NULL OR id_count > 1 THEN 1 END) AS bad_id_rows,
       COUNT_BIG(CASE WHEN cat IS NULL OR subcat IS NULL THEN 1 END) AS missing_labels,
       COUNT_BIG(CASE WHEN maintenance IS NULL OR maintenance NOT IN (N'Yes',N'No')
                      THEN 1 END) AS flags_to_review
FROM #category_review;

-- Grid 2: compare raw values with the proposed output.
SELECT raw_id, id, raw_cat, cat, raw_subcat, subcat, raw_maintenance, maintenance
FROM #category_review ORDER BY id;

-- Grid 3: these records block the refresh. Review the source before proceeding.
SELECT * FROM #category_review
WHERE id IS NULL OR id_count > 1 OR cat IS NULL OR subcat IS NULL
   OR maintenance IS NULL OR maintenance NOT IN (N'Yes',N'No')
ORDER BY id;

-- Grid 4: CRM references without ERP matches. Investigate before Gold joins.
SELECT cat_id, product_versions FROM #unmatched_products ORDER BY cat_id;

IF @apply = 0
BEGIN
    PRINT 'Preview only. No warehouse records changed.';
    DROP TABLE #category_review, #unmatched_products;
    RETURN;
END;

IF @expected = 0
    THROW 50301, 'Empty ERP source. Existing Silver rows preserved.', 1;
IF EXISTS (SELECT 1 FROM #category_review
           WHERE id IS NULL OR id_count > 1 OR cat IS NULL OR subcat IS NULL
              OR maintenance IS NULL OR maintenance NOT IN (N'Yes',N'No'))
    THROW 50302, 'Review invalid ERP rows in grid 3. Silver preserved.', 1;

BEGIN TRY
    BEGIN TRANSACTION;
    TRUNCATE TABLE silver.erp_px_cat_g1v2;

    -- dwh_create_date is populated by the Silver table default.
    INSERT INTO silver.erp_px_cat_g1v2 (id, cat, subcat, maintenance)
    SELECT id, cat, subcat, maintenance FROM #category_review;
    SET @loaded = ROWCOUNT_BIG();

    IF @loaded <> @expected OR
       (SELECT COUNT_BIG(*) FROM silver.erp_px_cat_g1v2) <> @expected
        THROW 50303, 'Category count mismatch.', 1;

    IF EXISTS (
        SELECT id, cat, subcat, maintenance FROM #category_review
        EXCEPT
        SELECT id, cat, subcat, maintenance FROM silver.erp_px_cat_g1v2
    )
        THROW 50304, 'Category values differ from staged rows.', 1;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'COMMITTED' AS load_status, @loaded AS rows_loaded,
       DATEDIFF_BIG(MILLISECOND, @start, SYSDATETIME()) AS elapsed_ms,
       CASE WHEN @products = 0 THEN 'CRM empty - coverage unknown'
            WHEN @unmatched > 0 THEN 'Review unmatched CRM categories in grid 4'
            ELSE 'All CRM category keys matched' END AS crm_coverage;
DROP TABLE #category_review, #unmatched_products;
GO
