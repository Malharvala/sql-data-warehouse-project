-- Additive setup only. Run in SSMS with autocommit enabled.
-- No tables are created or refreshed. Stop on any setup error.
USE master;
GO
IF DB_ID(N'DataWarehouse') IS NULL
    EXEC(N'CREATE DATABASE [DataWarehouse]');
GO
-- Execute in the target database explicitly so a failed switch cannot
-- create warehouse schemas in master.
EXEC [DataWarehouse].sys.sp_executesql N'
    IF SCHEMA_ID(N''bronze'') IS NULL
        EXEC(N''CREATE SCHEMA [bronze] AUTHORIZATION dbo'');
    IF SCHEMA_ID(N''silver'') IS NULL
        EXEC(N''CREATE SCHEMA [silver] AUTHORIZATION dbo'');
    IF SCHEMA_ID(N''gold'') IS NULL
        EXEC(N''CREATE SCHEMA [gold] AUTHORIZATION dbo'');
    SELECT DB_NAME() AS database_name, name AS schema_name
    FROM sys.schemas WHERE name IN (N''bronze'', N''silver'', N''gold'')
    ORDER BY name;';
GO
