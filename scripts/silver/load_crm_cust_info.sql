/*
===============================================================================
Silver Layer: CRM Customer Information
===============================================================================
Script Purpose:
    Clean and transform customer data from Bronze to Silver.

Transformations:
    - Remove duplicate customer records.
    - Exclude NULL customer IDs.
    - Remove unwanted spaces.
    - Standardize marital status.
    - Standardize gender values.
    - Validate customer record counts.

Author: Malhar Vala
===============================================================================
*/

USE DataWarehouse;
GO

SET XACT_ABORT ON;

DECLARE @start_time DATETIME2;
DECLARE @end_time DATETIME2;
DECLARE @row_count INT;

SET @start_time = SYSDATETIME();

BEGIN TRY

    BEGIN TRANSACTION;

    PRINT '==========================================';
    PRINT 'Loading silver.crm_cust_info';
    PRINT '==========================================';

    -- Truncate destination table

    TRUNCATE TABLE silver.crm_cust_info;

    -- Insert cleaned and transformed records

    INSERT INTO silver.crm_cust_info (
        cst_id,
        cst_key,
        cst_firstname,
        cst_lastname,
        cst_marital_status,
        cst_gndr,
        cst_create_date
    )

    SELECT
        cst_id,

        TRIM(cst_key) AS cst_key,

        TRIM(cst_firstname) AS cst_firstname,

        TRIM(cst_lastname) AS cst_lastname,

        -- Standardize marital status

        CASE
            WHEN UPPER(TRIM(cst_marital_status)) = 'M'
                THEN 'Married'
            WHEN UPPER(TRIM(cst_marital_status)) = 'S'
                THEN 'Single'
            ELSE 'n/a'
        END AS cst_marital_status,

        -- Standardize gender

        CASE
            WHEN UPPER(TRIM(cst_gndr)) = 'F'
                THEN 'Female'
            WHEN UPPER(TRIM(cst_gndr)) = 'M'
                THEN 'Male'
            ELSE 'n/a'
        END AS cst_gndr,

        cst_create_date

    FROM (
        SELECT
            *,
            ROW_NUMBER() OVER (
                PARTITION BY cst_id
                ORDER BY
                    cst_create_date DESC,
                    cst_key,
                    cst_firstname,
                    cst_lastname,
                    cst_marital_status,
                    cst_gndr
            ) AS flag_last

        FROM bronze.crm_cust_info

        WHERE cst_id IS NOT NULL

    ) AS t

    WHERE flag_last = 1;

    -- Capture inserted records

    SET @row_count = @@ROWCOUNT;

    -- Validate record count

    IF @row_count = 0
    BEGIN
        RAISERROR(
            'Customer load returned zero records.',
            16,
            1
        );
    END;

    IF @row_count <> (
        SELECT COUNT(DISTINCT cst_id)
        FROM bronze.crm_cust_info
    )
    BEGIN
        RAISERROR(
            'Customer record count validation failed.',
            16,
            1
        );
    END;

    COMMIT TRANSACTION;

    SET @end_time = SYSDATETIME();

    PRINT CONCAT('>> Rows Loaded: ', @row_count);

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

    PRINT '>> Customer Data Loaded Successfully';

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT 'Error Loading Customer Data';

    PRINT CONCAT('Error Message: ', ERROR_MESSAGE());
    PRINT CONCAT('Error Line: ', ERROR_LINE());

    THROW;

END CATCH;
GO

SELECT
    cst_id,
    COUNT(*)
FROM silver.crm_cust_info
GROUP BY cst_id
HAVING COUNT(*) > 1 OR cst_id IS NULL;

SELECT *
FROM silver.crm_cust_info
WHERE DATALENGTH(cst_firstname)
      <> DATALENGTH(TRIM(cst_firstname))
   OR DATALENGTH(cst_lastname)
      <> DATALENGTH(TRIM(cst_lastname))
   OR DATALENGTH(cst_key)
      <> DATALENGTH(TRIM(cst_key));

SELECT DISTINCT cst_gndr
FROM silver.crm_cust_info;

SELECT DISTINCT cst_marital_status
FROM silver.crm_cust_info;

SELECT
    COUNT(*) AS bronze_records,

    COUNT(DISTINCT cst_id) AS unique_customers,

    COUNT(*) - COUNT(cst_id) AS null_customer_ids,

    COUNT(cst_id) - COUNT(DISTINCT cst_id)
        AS duplicate_excess_records,

    (SELECT COUNT(*)
     FROM silver.crm_cust_info) AS silver_records

FROM bronze.crm_cust_info;

SELECT TOP 20 *
FROM silver.crm_cust_info
ORDER BY cst_id;