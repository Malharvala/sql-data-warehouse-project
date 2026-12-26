/*
===============================================================================
Stored Procedure: Load Bronze Layer
===============================================================================
Script Purpose:
    This stored procedure loads data into the Bronze layer
    from external CSV files.

    Actions Performed:
        - Truncates existing Bronze tables.
        - Loads CSV data using BULK INSERT.
        - Tracks individual table loading duration.
        - Tracks whole batch execution duration.
        - Displays the number of records loaded.
        - Handles errors using TRY-CATCH.
        - Rolls back changes in case of failure.

Parameters:
    None.

Usage:
    EXEC bronze.load_bronze;

Author: Malhar Vala
===============================================================================
*/

USE DataWarehouse;
GO

CREATE OR ALTER PROCEDURE bronze.load_bronze
AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    -- Declare variables for execution time tracking

    DECLARE @start_time DATETIME2,
            @end_time DATETIME2,
            @batch_start_time DATETIME2,
            @batch_end_time DATETIME2,
            @row_count INT,
            @total_rows BIGINT = 0,
            @error_message NVARCHAR(4000);

    BEGIN TRY

        -- Start tracking whole batch duration

        SET @batch_start_time = SYSDATETIME();

        PRINT '=============================================';
        PRINT 'Loading Bronze Layer';
        PRINT '=============================================';

        BEGIN TRANSACTION;

        -- =====================================================
        -- LOADING CRM TABLES
        -- =====================================================

        PRINT '---------------------------------------------';
        PRINT 'Loading CRM Tables';
        PRINT '---------------------------------------------';

        -- =====================================================
        -- 1. CRM CUSTOMER INFORMATION
        -- =====================================================

        SET @start_time = SYSDATETIME();

        PRINT '>> Truncating Table: bronze.crm_cust_info';

        TRUNCATE TABLE bronze.crm_cust_info;

        PRINT '>> Inserting Data Into: bronze.crm_cust_info';

        BULK INSERT bronze.crm_cust_info
        FROM 'C:\Users\malha\3D Objects\sql_data_warehouse\sql-data-warehouse-project-main\01_datasets\source_crm\cust_info.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @row_count = @@ROWCOUNT;
        SET @total_rows = @total_rows + @row_count;
        SET @end_time = SYSDATETIME();

        PRINT CONCAT('>> Rows Loaded: ', @row_count);

        PRINT CONCAT(
            '>> Load Duration: ',
            CAST(DATEDIFF_BIG(MILLISECOND,
                @start_time, @end_time) / 1000.0
                AS DECIMAL(18,3)),
            ' seconds'
        );

        PRINT '>> ------------------------------------------';

        -- =====================================================
        -- 2. CRM PRODUCT INFORMATION
        -- =====================================================

        SET @start_time = SYSDATETIME();

        PRINT '>> Truncating Table: bronze.crm_prd_info';

        TRUNCATE TABLE bronze.crm_prd_info;

        PRINT '>> Inserting Data Into: bronze.crm_prd_info';

        BULK INSERT bronze.crm_prd_info
        FROM 'C:\Users\malha\3D Objects\sql_data_warehouse\sql-data-warehouse-project-main\01_datasets\source_crm\prd_info.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @row_count = @@ROWCOUNT;
        SET @total_rows = @total_rows + @row_count;
        SET @end_time = SYSDATETIME();

        PRINT CONCAT('>> Rows Loaded: ', @row_count);

        PRINT CONCAT(
            '>> Load Duration: ',
            CAST(DATEDIFF_BIG(MILLISECOND,
                @start_time, @end_time) / 1000.0
                AS DECIMAL(18,3)),
            ' seconds'
        );

        PRINT '>> ------------------------------------------';

        -- =====================================================
        -- 3. CRM SALES DETAILS
        -- =====================================================

        SET @start_time = SYSDATETIME();

        PRINT '>> Truncating Table: bronze.crm_sales_details';

        TRUNCATE TABLE bronze.crm_sales_details;

        PRINT '>> Inserting Data Into: bronze.crm_sales_details';

        BULK INSERT bronze.crm_sales_details
        FROM 'C:\Users\malha\3D Objects\sql_data_warehouse\sql-data-warehouse-project-main\01_datasets\source_crm\sales_details.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @row_count = @@ROWCOUNT;
        SET @total_rows = @total_rows + @row_count;
        SET @end_time = SYSDATETIME();

        PRINT CONCAT('>> Rows Loaded: ', @row_count);

        PRINT CONCAT(
            '>> Load Duration: ',
            CAST(DATEDIFF_BIG(MILLISECOND,
                @start_time, @end_time) / 1000.0
                AS DECIMAL(18,3)),
            ' seconds'
        );

        PRINT '>> ------------------------------------------';

        -- =====================================================
        -- LOADING ERP TABLES
        -- =====================================================

        PRINT '---------------------------------------------';
        PRINT 'Loading ERP Tables';
        PRINT '---------------------------------------------';

        -- =====================================================
        -- 4. ERP CUSTOMER DEMOGRAPHICS
        -- =====================================================

        SET @start_time = SYSDATETIME();

        PRINT '>> Truncating Table: bronze.erp_cust_az12';

        TRUNCATE TABLE bronze.erp_cust_az12;

        PRINT '>> Inserting Data Into: bronze.erp_cust_az12';

        BULK INSERT bronze.erp_cust_az12
        FROM 'C:\Users\malha\3D Objects\sql_data_warehouse\sql-data-warehouse-project-main\01_datasets\source_erp\CUST_AZ12.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @row_count = @@ROWCOUNT;
        SET @total_rows = @total_rows + @row_count;
        SET @end_time = SYSDATETIME();

        PRINT CONCAT('>> Rows Loaded: ', @row_count);

        PRINT CONCAT(
            '>> Load Duration: ',
            CAST(DATEDIFF_BIG(MILLISECOND,
                @start_time, @end_time) / 1000.0
                AS DECIMAL(18,3)),
            ' seconds'
        );

        PRINT '>> ------------------------------------------';

        -- =====================================================
        -- 5. ERP CUSTOMER LOCATIONS
        -- =====================================================

        SET @start_time = SYSDATETIME();

        PRINT '>> Truncating Table: bronze.erp_loc_a101';

        TRUNCATE TABLE bronze.erp_loc_a101;

        PRINT '>> Inserting Data Into: bronze.erp_loc_a101';

        BULK INSERT bronze.erp_loc_a101
        FROM 'C:\Users\malha\3D Objects\sql_data_warehouse\sql-data-warehouse-project-main\01_datasets\source_erp\LOC_A101.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @row_count = @@ROWCOUNT;
        SET @total_rows = @total_rows + @row_count;
        SET @end_time = SYSDATETIME();

        PRINT CONCAT('>> Rows Loaded: ', @row_count);

        PRINT CONCAT(
            '>> Load Duration: ',
            CAST(DATEDIFF_BIG(MILLISECOND,
                @start_time, @end_time) / 1000.0
                AS DECIMAL(18,3)),
            ' seconds'
        );

        PRINT '>> ------------------------------------------';

        -- =====================================================
        -- 6. ERP PRODUCT CATEGORIES
        -- =====================================================

        SET @start_time = SYSDATETIME();

        PRINT '>> Truncating Table: bronze.erp_px_cat_g1v2';

        TRUNCATE TABLE bronze.erp_px_cat_g1v2;

        PRINT '>> Inserting Data Into: bronze.erp_px_cat_g1v2';

        BULK INSERT bronze.erp_px_cat_g1v2
        FROM 'C:\Users\malha\3D Objects\sql_data_warehouse\sql-data-warehouse-project-main\01_datasets\source_erp\PX_CAT_G1V2.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @row_count = @@ROWCOUNT;
        SET @total_rows = @total_rows + @row_count;
        SET @end_time = SYSDATETIME();

        PRINT CONCAT('>> Rows Loaded: ', @row_count);

        PRINT CONCAT(
            '>> Load Duration: ',
            CAST(DATEDIFF_BIG(MILLISECOND,
                @start_time, @end_time) / 1000.0
                AS DECIMAL(18,3)),
            ' seconds'
        );

        PRINT '>> ------------------------------------------';

        -- =====================================================
        -- DATA VALIDATION
        -- =====================================================

        PRINT '>> Validating Bronze Layer Tables';

        IF (
            NOT EXISTS (SELECT 1 FROM bronze.crm_cust_info)
            OR NOT EXISTS (SELECT 1 FROM bronze.crm_prd_info)
            OR NOT EXISTS (SELECT 1 FROM bronze.crm_sales_details)
            OR NOT EXISTS (SELECT 1 FROM bronze.erp_cust_az12)
            OR NOT EXISTS (SELECT 1 FROM bronze.erp_loc_a101)
            OR NOT EXISTS (SELECT 1 FROM bronze.erp_px_cat_g1v2)
        )
        BEGIN
            RAISERROR(
                'Validation failed: One or more tables are empty.',
                16,
                1
            );
        END;

        PRINT '>> Empty Table Validation Passed';

        -- Commit all successful operations

        COMMIT TRANSACTION;

        -- =====================================================
        -- CALCULATE WHOLE BATCH EXECUTION DURATION
        -- =====================================================

        SET @batch_end_time = SYSDATETIME();

        PRINT '=============================================';
        PRINT 'Loading Bronze Layer is Completed';
        PRINT '=============================================';

        PRINT CONCAT(
            '>> Batch Start Time: ',
            CONVERT(VARCHAR(23), @batch_start_time, 121)
        );

        PRINT CONCAT(
            '>> Batch End Time: ',
            CONVERT(VARCHAR(23), @batch_end_time, 121)
        );

        PRINT CONCAT(
            '>> Total Records Loaded: ',
            @total_rows
        );

        PRINT CONCAT(
            '>> Total Load Duration: ',
            CAST(
                DATEDIFF_BIG(
                    MILLISECOND,
                    @batch_start_time,
                    @batch_end_time
                ) / 1000.0
                AS DECIMAL(18,3)
            ),
            ' seconds'
        );

        PRINT CONCAT(
            '>> Total Load Duration: ',
            DATEDIFF_BIG(
                MILLISECOND,
                @batch_start_time,
                @batch_end_time
            ),
            ' milliseconds'
        );

        PRINT '>> Execution Status: SUCCESS';
        PRINT '=============================================';

    END TRY

    -- =========================================================
    -- ERROR HANDLING
    -- =========================================================

    BEGIN CATCH

        SET @error_message = ERROR_MESSAGE();

        IF @@TRANCOUNT > 0
        BEGIN
            ROLLBACK TRANSACTION;
        END;

        SET @batch_end_time = SYSDATETIME();

        PRINT '=============================================';
        PRINT 'ERROR DURING LOADING OF BRONZE LAYER';
        PRINT '=============================================';

        PRINT CONCAT('Error Message: ', ERROR_MESSAGE());
        PRINT CONCAT('Error Number: ', ERROR_NUMBER());
        PRINT CONCAT('Error Severity: ', ERROR_SEVERITY());
        PRINT CONCAT('Error State: ', ERROR_STATE());
        PRINT CONCAT('Error Line: ', ERROR_LINE());
        PRINT CONCAT('Error Procedure: ', ERROR_PROCEDURE());

        PRINT CONCAT(
            '>> Failed Batch Duration: ',
            CAST(
                DATEDIFF_BIG(
                    MILLISECOND,
                    @batch_start_time,
                    @batch_end_time
                ) / 1000.0
                AS DECIMAL(18,3)
            ),
            ' seconds'
        );

        PRINT '>> Execution Status: FAILED';
        PRINT '=============================================';

        RAISERROR('%s', 16, 1, @error_message);

    END CATCH;

END;
GO