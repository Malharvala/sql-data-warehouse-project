/*
===============================================================================
DDL Script: Create Bronze Tables
===============================================================================
Script Purpose:
    This script creates six tables in the 'bronze' schema
    to store raw data from CRM and ERP source systems.

    Existing tables are dropped and recreated.

Source Systems:
    1. CRM - Customer, Product and Sales Information
    2. ERP - Customer Demographics, Locations and Product Categories

WARNING:
    Executing this script will delete existing Bronze tables
    and their data. Reload the source files after execution.

Author: Malhar Vala
===============================================================================
*/

USE DataWarehouse;
GO

-- =============================================================================
-- CRM SOURCE TABLES
-- =============================================================================

-- 1. CRM Customer Information
IF OBJECT_ID('bronze.crm_cust_info', 'U') IS NOT NULL
    DROP TABLE bronze.crm_cust_info;
GO

CREATE TABLE bronze.crm_cust_info (
    cst_id              INT,
    cst_key             NVARCHAR(50),
    cst_firstname       NVARCHAR(50),
    cst_lastname        NVARCHAR(50),
    cst_marital_status  NVARCHAR(50),
    cst_gndr            NVARCHAR(50),
    cst_create_date     DATE
);
GO

-- 2. CRM Product Information
IF OBJECT_ID('bronze.crm_prd_info', 'U') IS NOT NULL
    DROP TABLE bronze.crm_prd_info;
GO

CREATE TABLE bronze.crm_prd_info (
    prd_id              INT,
    prd_key             NVARCHAR(50),
    prd_nm              NVARCHAR(100),
    prd_cost            INT,
    prd_line            NVARCHAR(50),
    prd_start_dt        DATE,
    prd_end_dt          DATE
);
GO

-- 3. CRM Sales Details
IF OBJECT_ID('bronze.crm_sales_details', 'U') IS NOT NULL
    DROP TABLE bronze.crm_sales_details;
GO

CREATE TABLE bronze.crm_sales_details (
    sls_ord_num         NVARCHAR(50),
    sls_prd_key         NVARCHAR(50),
    sls_cust_id         INT,
    sls_order_dt        INT,
    sls_ship_dt         INT,
    sls_due_dt          INT,
    sls_sales           INT,
    sls_quantity        INT,
    sls_price           INT
);
GO

-- =============================================================================
-- ERP SOURCE TABLES
-- =============================================================================

-- 4. ERP Customer Demographics
IF OBJECT_ID('bronze.erp_cust_az12', 'U') IS NOT NULL
    DROP TABLE bronze.erp_cust_az12;
GO

CREATE TABLE bronze.erp_cust_az12 (
    cid                 NVARCHAR(50),
    bdate               DATE,
    gen                 NVARCHAR(50)
);
GO

-- 5. ERP Customer Location
IF OBJECT_ID('bronze.erp_loc_a101', 'U') IS NOT NULL
    DROP TABLE bronze.erp_loc_a101;
GO

CREATE TABLE bronze.erp_loc_a101 (
    cid                 NVARCHAR(50),
    cntry               NVARCHAR(50)
);
GO

-- 6. ERP Product Categories
IF OBJECT_ID('bronze.erp_px_cat_g1v2', 'U') IS NOT NULL
    DROP TABLE bronze.erp_px_cat_g1v2;
GO

CREATE TABLE bronze.erp_px_cat_g1v2 (
    id                  NVARCHAR(50),
    cat                 NVARCHAR(50),
    subcat              NVARCHAR(50),
    maintenance         NVARCHAR(50)
);
GO

SELECT
    TABLE_SCHEMA,
    TABLE_NAME,
    COUNT(*) AS column_count
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'bronze'
GROUP BY TABLE_SCHEMA, TABLE_NAME
ORDER BY TABLE_NAME;