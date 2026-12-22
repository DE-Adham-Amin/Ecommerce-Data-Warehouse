/*
    Stored Procedure: Load Bronze Layer
    ====================================

    Script Purpose:
    This stored procedure loads raw data from E-Commerce CSV files
    into their corresponding tables in the Bronze layer.

    Loading Strategy:
    1. Truncate existing data from each Bronze table.
    2. Load fresh data using BULK INSERT.
    3. Measure and display the loading duration for each table.
    4. Measure and display the total batch execution time.
    5. Handle errors using TRY...CATCH.

    Source System:
    - E-Commerce Dataset

    Tables Loaded:
    1. bronze.customers_raw_messy
    2. bronze.orders_raw_messy
    3. bronze.products_raw_messy
    4. bronze.payments_raw_messy

    Important Notes:
    - Existing data is deleted before each load.
    - CSV files are accessed from the Docker container.
    - FIRSTROW = 2 skips the CSV header.
    - FIELDTERMINATOR = ',' separates columns.
    - TABLOCK optimizes bulk insert operations.
    - No data cleaning or transformations are applied.
    - Raw source data is loaded into the Bronze layer.
*/

USE EcommerceDW;

GO

-- =====================================================
-- Create Stored Procedure: bronze.load_bronze
-- =====================================================

CREATE OR ALTER PROCEDURE bronze.load_bronze
AS
BEGIN
    BEGIN TRY

        -- Declare variables for tracking execution time
        DECLARE
            @start_date AS DATETIME,
            @end_date AS DATETIME,
            @batch_start_time AS DATETIME,
            @batch_end_time AS DATETIME;

        -- =====================================================
        -- Start Bronze Layer Loading
        -- =====================================================

        PRINT '=====================================================';
        PRINT '              BRONZE LAYER LOADING                  ';
        PRINT '=====================================================';

        SET @batch_start_time = GETDATE();

        -- =====================================================
        -- E-COMMERCE SOURCE SYSTEM
        -- =====================================================

        PRINT '';
        PRINT '-----------------------------------------------------';
        PRINT '           LOADING E-COMMERCE TABLES                 ';
        PRINT '-----------------------------------------------------';

        -- -----------------------------------------------------
        -- 1. Load Customers
        -- -----------------------------------------------------

        SET @start_date = GETDATE();

        PRINT '';
        PRINT '>> Loading Table: bronze.customers_raw_messy';

        TRUNCATE TABLE bronze.customers_raw_messy;

        BULK INSERT bronze.customers_raw_messy
        FROM '/var/opt/mssql/datasets/customers_raw_messy.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @end_date = GETDATE();

        PRINT '   Status: SUCCESS';
        PRINT '   Duration: ' +
              CAST(DATEDIFF(SECOND, @start_date, @end_date) AS VARCHAR) +
              ' Seconds';

        -- -----------------------------------------------------
        -- 2. Load Orders
        -- -----------------------------------------------------

        SET @start_date = GETDATE();

        PRINT '';
        PRINT '>> Loading Table: bronze.orders_raw_messy';

        TRUNCATE TABLE bronze.orders_raw_messy;

        BULK INSERT bronze.orders_raw_messy
        FROM '/var/opt/mssql/datasets/orders_raw_messy.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @end_date = GETDATE();

        PRINT '   Status: SUCCESS';
        PRINT '   Duration: ' +
              CAST(DATEDIFF(SECOND, @start_date, @end_date) AS VARCHAR) +
              ' Seconds';

        -- -----------------------------------------------------
        -- 3. Load Products
        -- -----------------------------------------------------

        SET @start_date = GETDATE();

        PRINT '';
        PRINT '>> Loading Table: bronze.products_raw_messy';

        TRUNCATE TABLE bronze.products_raw_messy;

        BULK INSERT bronze.products_raw_messy
        FROM '/var/opt/mssql/datasets/products_raw_messy.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @end_date = GETDATE();

        PRINT '   Status: SUCCESS';
        PRINT '   Duration: ' +
              CAST(DATEDIFF(SECOND, @start_date, @end_date) AS VARCHAR) +
              ' Seconds';

        -- -----------------------------------------------------
        -- 4. Load Payments
        -- -----------------------------------------------------

        SET @start_date = GETDATE();

        PRINT '';
        PRINT '>> Loading Table: bronze.payments_raw_messy';

        TRUNCATE TABLE bronze.payments_raw_messy;

        BULK INSERT bronze.payments_raw_messy
        FROM '/var/opt/mssql/datasets/payments_raw_messy.csv'
        WITH (
            FIRSTROW = 2,
            FIELDTERMINATOR = ',',
            TABLOCK
        );

        SET @end_date = GETDATE();

        PRINT '   Status: SUCCESS';
        PRINT '   Duration: ' +
              CAST(DATEDIFF(SECOND, @start_date, @end_date) AS VARCHAR) +
              ' Seconds';

        -- =====================================================
        -- Batch Execution Summary
        -- =====================================================

        SET @batch_end_time = GETDATE();

        PRINT '';
        PRINT '=====================================================';
        PRINT '           BRONZE LOADING SUMMARY                   ';
        PRINT '=====================================================';
        PRINT '   Status: SUCCESS';
        PRINT '   Total Execution Time: ' +
              CAST(DATEDIFF(SECOND, @batch_start_time, @batch_end_time) AS VARCHAR) +
              ' Seconds';
        PRINT '=====================================================';
        PRINT '          BRONZE LAYER LOAD COMPLETED                ';
        PRINT '=====================================================';

    END TRY

    BEGIN CATCH

        -- =====================================================
        -- Error Handling
        -- =====================================================

        PRINT '';
        PRINT '=====================================================';
        PRINT '              BRONZE LOADING FAILED                  ';
        PRINT '=====================================================';
        PRINT '   Error Message: ' + ERROR_MESSAGE();
        PRINT '   Error Number: ' + CAST(ERROR_NUMBER() AS VARCHAR);
        PRINT '   Error State: ' + CAST(ERROR_STATE() AS VARCHAR);
        PRINT '   Error Line: ' + CAST(ERROR_LINE() AS VARCHAR);
        PRINT '=====================================================';

        THROW;

    END CATCH
END;

GO

-- =====================================================
-- Execute Bronze Loading Procedure
-- =====================================================

EXECUTE bronze.load_bronze;
