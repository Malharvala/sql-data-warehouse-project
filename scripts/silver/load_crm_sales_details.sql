/*
===============================================================================
Silver Layer: CRM Sales Details
===============================================================================
Script Purpose:
    Clean, standardize and transform CRM sales transactions.

Transformations:
    - Remove unwanted spaces.
    - Convert integer dates into DATE data types.
    - Handle invalid calendar dates.
    - Recalculate inconsistent sales amounts.
    - Derive missing or invalid prices.
    - Prevent division by zero.
    - Preserve unresolved values as NULL.

Business Assumptions:
    - Sales represent gross sales without discounts or returns.
    - Valid positive unit prices and quantities are authoritative.
    - Source monetary values use whole-number amounts.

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
DECLARE @unresolved_count INT;

SET @start_time = SYSDATETIME();

IF @@TRANCOUNT <> 0
BEGIN
    THROW 50000, 'Use a session without an open transaction.', 1;
END;

BEGIN TRY

    BEGIN TRANSACTION;

    PRINT '=============================================';
    PRINT 'Loading silver.crm_sales_details';
    PRINT '=============================================';

    -- =====================================================
    -- TRUNCATE DESTINATION TABLE
    -- =====================================================

    PRINT '>> Truncating Table: silver.crm_sales_details';

    TRUNCATE TABLE silver.crm_sales_details;

    PRINT '>> Inserting Data Into: silver.crm_sales_details';

    -- =====================================================
    -- CLEAN AND TRANSFORM SALES DATA
    -- =====================================================

    ;WITH cleaned_sales AS
    (
        SELECT

            TRIM(sls_ord_num) AS sls_ord_num,

            TRIM(sls_prd_key) AS sls_prd_key,

            sls_cust_id,

            -- Transform order date

            CASE
                WHEN sls_order_dt <= 0
                    OR LEN(sls_order_dt) <> 8
                THEN NULL

                ELSE TRY_CONVERT(
                    DATE,
                    CAST(sls_order_dt AS VARCHAR(11)),
                    112
                )
            END AS sls_order_dt,

            -- Transform shipping date

            CASE
                WHEN sls_ship_dt <= 0
                    OR LEN(sls_ship_dt) <> 8
                THEN NULL

                ELSE TRY_CONVERT(
                    DATE,
                    CAST(sls_ship_dt AS VARCHAR(11)),
                    112
                )
            END AS sls_ship_dt,

            -- Transform due date

            CASE
                WHEN sls_due_dt <= 0
                    OR LEN(sls_due_dt) <> 8
                THEN NULL

                ELSE TRY_CONVERT(
                    DATE,
                    CAST(sls_due_dt AS VARCHAR(11)),
                    112
                )
            END AS sls_due_dt,

            sls_sales,

            sls_quantity,

            sls_price

        FROM bronze.crm_sales_details
    ),

    corrected_prices AS
    (
        SELECT
            *,

            -- Derive missing or invalid unit prices

            CASE
                WHEN sls_price > 0
                    THEN sls_price

                WHEN sls_sales > 0
                    AND sls_quantity > 0
                    AND CAST(sls_sales AS BIGINT)
                        % NULLIF(sls_quantity, 0) = 0

                THEN CAST(sls_sales AS BIGINT)
                     / NULLIF(sls_quantity, 0)

                ELSE NULL

            END AS corrected_price

        FROM cleaned_sales
    )

    INSERT INTO silver.crm_sales_details (
        sls_ord_num,
        sls_prd_key,
        sls_cust_id,
        sls_order_dt,
        sls_ship_dt,
        sls_due_dt,
        sls_sales,
        sls_quantity,
        sls_price
    )

    SELECT

        sls_ord_num,

        sls_prd_key,

        sls_cust_id,

        sls_order_dt,

        sls_ship_dt,

        sls_due_dt,

        -- Recalculate sales using valid quantity and price

        CASE
            WHEN sls_quantity > 0
                AND corrected_price > 0

            THEN TRY_CONVERT(
                INT,
                CAST(sls_quantity AS BIGINT) * corrected_price
            )

            WHEN sls_sales > 0
                THEN sls_sales

            ELSE NULL

        END AS sls_sales,

        sls_quantity,

        corrected_price AS sls_price

    FROM corrected_prices;

    -- =====================================================
    -- CAPTURE ROW COUNT
    -- =====================================================

    SET @row_count = @@ROWCOUNT;

    -- =====================================================
    -- DATA VALIDATION
    -- =====================================================

    IF @row_count = 0
    BEGIN
        THROW 50001, 'Sales table is empty.', 1;
    END;

    IF @row_count <> (
        SELECT COUNT(*)
        FROM bronze.crm_sales_details
    )
    BEGIN
        THROW 50002, 'Sales record count mismatch.', 1;
    END;

    -- Identify unresolved data quality issues

    SELECT
        @unresolved_count = COUNT(*)
    FROM silver.crm_sales_details
    WHERE sls_sales IS NULL
       OR sls_price IS NULL
       OR sls_quantity IS NULL
       OR sls_quantity <= 0
       OR sls_order_dt IS NULL
       OR sls_ship_dt IS NULL
       OR sls_due_dt IS NULL
       OR sls_order_dt > sls_ship_dt
       OR sls_order_dt > sls_due_dt;

    -- =====================================================
    -- COMMIT TRANSACTION
    -- =====================================================

    COMMIT TRANSACTION;

    SET @end_time = SYSDATETIME();

    PRINT '=============================================';

    PRINT CONCAT(
        '>> Rows Loaded: ',
        @row_count
    );

    PRINT CONCAT(
        '>> Rows Requiring Review: ',
        @unresolved_count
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

    IF @unresolved_count > 0
        PRINT '>> Status: COMPLETED WITH WARNINGS';
    ELSE
        PRINT '>> Status: SUCCESS';

    PRINT 'CRM Sales Details Loaded';
    PRINT '=============================================';

END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    PRINT '=============================================';
    PRINT 'ERROR LOADING CRM SALES DETAILS';
    PRINT '=============================================';

    PRINT CONCAT('Error Message: ', ERROR_MESSAGE());
    PRINT CONCAT('Error Number: ', ERROR_NUMBER());
    PRINT CONCAT('Error Line: ', ERROR_LINE());
    PRINT CONCAT('Error State: ', ERROR_STATE());

    THROW;

END CATCH;
GO

