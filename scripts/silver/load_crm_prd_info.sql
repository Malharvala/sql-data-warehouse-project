/*
===============================================================================
Silver Layer: CRM Product Information
===============================================================================
Script Purpose:
    Clean and transform CRM product information.

Transformations:
    - Extract product category identifiers.
    - Extract product business keys.
    - Remove unwanted spaces.
    - Preserve unknown product costs.
    - Standardize product line values.
    - Reconstruct historical product validity periods.
    - Validate transformed records.

Author: Malhar Vala
===============================================================================
*/

USE DataWarehouse;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @start_time DATETIME2;
DECLARE @end_time DATETIME2;
DECLARE @row_count INT;

SET @start_time = SYSDATETIME();

IF @@TRANCOUNT <> 0
BEGIN
    THROW 50000, 'Use a session without an open transaction.', 1;
END;

BEGIN TRY

    BEGIN TRANSACTION;

    PRINT '=============================================';
    PRINT 'Loading silver.crm_prd_info';
    PRINT '=============================================';

    -- Validate product identifiers

    IF EXISTS (
        SELECT prd_id
        FROM bronze.crm_prd_info
        GROUP BY prd_id
        HAVING COUNT(*) > 1 OR prd_id IS NULL
    )
    BEGIN
        THROW 50001, 'Duplicate or NULL product IDs found.', 1;
    END;

    -- Validate product keys and start dates

    IF EXISTS (
        SELECT 1
        FROM bronze.crm_prd_info
        WHERE prd_key IS NULL
           OR LEN(TRIM(prd_key)) < 7
           OR TRIM(prd_key) NOT LIKE '__-__-%'
           OR prd_start_dt IS NULL
    )
    BEGIN
        THROW 50002, 'Invalid product key or start date.', 1;
    END;

    -- Check for ambiguous historical records

    IF EXISTS (
        SELECT
            TRIM(prd_key),
            prd_start_dt
        FROM bronze.crm_prd_info
        GROUP BY
            TRIM(prd_key),
            prd_start_dt
        HAVING COUNT(*) > 1
    )
    BEGIN
        THROW 50003, 'Duplicate product start dates found.', 1;
    END;

    -- Truncate destination table

    PRINT '>> Truncating Table: silver.crm_prd_info';

    TRUNCATE TABLE silver.crm_prd_info;

    PRINT '>> Inserting Data Into: silver.crm_prd_info';

    -- Transform and load product information

    INSERT INTO silver.crm_prd_info (
        prd_id,
        cat_id,
        prd_key,
        prd_nm,
        prd_cost,
        prd_line,
        prd_start_dt,
        prd_end_dt
    )

    SELECT

        prd_id,

        -- Extract category identifier

        REPLACE(
            SUBSTRING(TRIM(prd_key), 1, 5),
            '-',
            '_'
        ) AS cat_id,

        -- Extract product identifier

        SUBSTRING(
            TRIM(prd_key),
            7,
            LEN(TRIM(prd_key))
        ) AS prd_key,

        -- Remove unwanted spaces

        TRIM(prd_nm) AS prd_nm,

        -- Preserve missing product costs

        prd_cost,

        -- Standardize product line

        CASE UPPER(TRIM(prd_line))
            WHEN 'M' THEN 'Mountain'
            WHEN 'R' THEN 'Road'
            WHEN 'S' THEN 'Other Sales'
            WHEN 'T' THEN 'Touring'
            ELSE 'n/a'
        END AS prd_line,

        prd_start_dt,

        -- Calculate historical product end dates

        DATEADD(
            DAY,
            -1,
            LEAD(prd_start_dt) OVER (
                PARTITION BY TRIM(prd_key)
                ORDER BY prd_start_dt
            )
        ) AS prd_end_dt

    FROM bronze.crm_prd_info;

    -- Capture record count

    SET @row_count = @@ROWCOUNT;

    -- Validate inserted records

    IF @row_count = 0
    BEGIN
        THROW 50004, 'Product table is empty.', 1;
    END;

    IF @row_count <> (
        SELECT COUNT(*)
        FROM bronze.crm_prd_info
    )
    BEGIN
        THROW 50005, 'Product record count mismatch.', 1;
    END;

    -- Validate date ranges

    IF EXISTS (
        SELECT 1
        FROM silver.crm_prd_info
        WHERE prd_end_dt < prd_start_dt
    )
    BEGIN
        THROW 50006, 'Invalid product date ranges found.', 1;
    END;

    -- Commit successful loading

    COMMIT TRANSACTION;

    SET @end_time = SYSDATETIME();

    PRINT CONCAT(
        '>> Rows Loaded: ',
        @row_count
    );

    PRINT CONCAT(
        '>> Load Duration: ',
        CAST(
            DATEDIFF_BIG(
                MILLISECOND,
                @start_time,
                @end_time
            ) / 1000.0
            AS DECIMAL(18,3)
        ),
        ' seconds'
    );

    PRINT '>> Execution Status: SUCCESS';

    PRINT '=============================================';
    PRINT 'CRM Product Information Loaded Successfully';
    PRINT '=============================================';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    PRINT '=============================================';
    PRINT 'ERROR LOADING CRM PRODUCT INFORMATION';
    PRINT '=============================================';

    PRINT CONCAT('Error Message: ', ERROR_MESSAGE());
    PRINT CONCAT('Error Number: ', ERROR_NUMBER());
    PRINT CONCAT('Error Line: ', ERROR_LINE());
    PRINT CONCAT('Error State: ', ERROR_STATE());

    THROW;

END CATCH;
GO






