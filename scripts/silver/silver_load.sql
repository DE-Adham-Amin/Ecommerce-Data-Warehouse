/*
===============================================================================
    Stored Procedure: Load Silver Layer
===============================================================================

    Script Purpose:
        This stored procedure loads cleaned and transformed data from the
        Bronze layer into the corresponding tables in the Silver layer
        of the EcommerceDW database.

    Loading Strategy:
        1. Truncate existing data from each Silver table.
        2. Extract raw data from the Bronze layer.
        3. Clean and standardize raw data during the INSERT operation.
        4. Remove duplicate records using ROW_NUMBER().
        5. Handle missing, invalid, and inconsistent values.
        6. Convert raw date values into valid DATE data types.
        7. Validate and standardize numeric values.
        8. Measure and display the loading duration for each table.
        9. Measure and display the total batch execution time.
        10. Handle runtime errors using TRY...CATCH.

    Source Layer:
        - Bronze Layer: Contains raw and unprocessed Ecommerce data.

    Target Layer:
        - Silver Layer: Contains cleaned and standardized Ecommerce data.

    Tables Loaded:

        1. silver.customer
           - Remove duplicate customer records.
           - Standardize customer names and email addresses.
           - Handle missing city and state values.
           - Convert registration dates into DATE format.

        2. silver.product
           - Remove duplicate product records.
           - Standardize product names and categories.
           - Handle missing product categories.
           - Handle missing and invalid product prices.

        3. silver.orders
           - Remove duplicate order records.
           - Convert order dates into DATE format.
           - Standardize order status values.
           - Correct invalid quantities and unit prices.
           - Validate and handle inconsistent total amounts.

        4. silver.payments
           - Standardize payment methods and statuses.
           - Convert payment dates into DATE format.
           - Handle missing and negative payment amounts.

    Important Notes:
        1. Existing Silver data is deleted before each loading operation.
        2. Data transformations are performed during the INSERT operation.
        3. ROW_NUMBER() is used to identify duplicate records.
        4. TRY_CONVERT() is used to safely convert date values.
        5. TRIM() and LOWER() are used to standardize text values.
        6. TRY...CATCH is used to handle runtime errors.
        7. The dwh_create_date column is populated automatically through
           its DEFAULT constraint.

===============================================================================
*/

USE EcommerceDW;

GO

-- ============================================================================
-- Create Stored Procedure: silver.load_silver
-- ============================================================================
-- Purpose:
--     Load cleaned and transformed data from Bronze into Silver.
-- ============================================================================

CREATE OR ALTER PROCEDURE silver.load_silver
AS
BEGIN
    BEGIN TRY

        -- Declare variables for tracking execution time
        DECLARE @start_date AS DATETIME,
                @end_date AS DATETIME,
                @batch_start_time AS DATETIME,
                @batch_end_time AS DATETIME;

        -- ============================================================================
        -- Start Silver Layer Loading
        -- ============================================================================

        PRINT '=====================================================';
        PRINT '              SILVER LAYER LOADING                  ';
        PRINT '=====================================================';

        -- Record the batch start time
        SET @batch_start_time = GETDATE();


        -- ============================================================================
        -- CUSTOMERS TABLE
        -- ============================================================================

        PRINT '';
        PRINT '-----------------------------------------------------';
        PRINT '              LOADING CUSTOMER TABLE                 ';
        PRINT '-----------------------------------------------------';

        -- ---------------------------------------------------------------------
        -- 1. Load Customer Information
        -- ---------------------------------------------------------------------
        -- Transformations:
        --     - Remove duplicate customer records.
        --     - Standardize customer names and email addresses.
        --     - Handle missing city and state values.
        --     - Convert registration dates into DATE format.

        SET @start_date = GETDATE();

        PRINT '';
        PRINT '>> Loading Table: silver.customers';

        -- Remove existing data before loading fresh data
        TRUNCATE TABLE silver.customers;

        -- Insert transformed customer records
        INSERT INTO silver.customers (
            customer_id,
            customer_name,
            email,
            city,
            state,
            registration_date
        )
        SELECT customer_id,
               LOWER(TRIM(customer_name)) AS customer_name,
               LOWER(TRIM(email)) AS email,
               CASE
                   WHEN city IS NULL THEN 'N/A'
                   ELSE LOWER(TRIM(city))
               END AS city,
               CASE
                   WHEN state IS NULL THEN 'N/A'
                   ELSE LOWER(TRIM(state))
               END AS state,
               CASE
                   WHEN TRY_CONVERT(DATE, registration_date, 23) IS NOT NULL
                       THEN TRY_CONVERT(DATE, registration_date, 23)
                   WHEN TRY_CONVERT(DATE, registration_date, 110) IS NOT NULL
                       THEN TRY_CONVERT(DATE, registration_date, 110)
                   WHEN TRY_CONVERT(DATE, registration_date, 111) IS NOT NULL
                       THEN TRY_CONVERT(DATE, registration_date, 111)
                   WHEN TRY_CONVERT(DATE, registration_date, 101) IS NOT NULL
                       THEN TRY_CONVERT(DATE, registration_date, 101)
                   WHEN TRY_CONVERT(DATE, registration_date, 103) IS NOT NULL
                       THEN TRY_CONVERT(DATE, registration_date, 103)
               END AS registration_date
        FROM (
            SELECT ROW_NUMBER() OVER (
                       PARTITION BY customer_id
                       ORDER BY registration_date
                   ) AS flag,
                   *
            FROM bronze.customers_raw_messy
        ) AS t
        WHERE flag = 1;

        -- Calculate and display customer loading duration
        SET @end_date = GETDATE();

        PRINT '   Status: SUCCESS';
        PRINT '   Duration: ' + CAST(DATEDIFF(SECOND, @start_date, @end_date) AS VARCHAR) + ' Seconds';


        -- ============================================================================
        -- PRODUCTS TABLE
        -- ============================================================================

        -- ---------------------------------------------------------------------
        -- 2. Load Product Information
        -- ---------------------------------------------------------------------
        -- Transformations:
        --     - Remove duplicate product records.
        --     - Standardize product names and categories.
        --     - Handle missing product categories.
        --     - Replace missing prices with zero.

        SET @start_date = GETDATE();

        PRINT '';
        PRINT '>> Loading Table: silver.products';

        -- Remove existing data before loading fresh data
        TRUNCATE TABLE silver.products;

        -- Insert transformed product records
        INSERT INTO silver.products (
            product_id,
            product_name,
            category,
            price
        )
        SELECT product_id,
               LOWER(TRIM(product_name)) AS product_name,
               CASE
                   WHEN category IS NULL THEN 'N/A'
                   ELSE LOWER(TRIM(category))
               END AS category,
               CASE
                   WHEN price IS NULL THEN 0
                   ELSE price
               END AS price
        FROM (
            SELECT ROW_NUMBER() OVER (
                       PARTITION BY product_id
                       ORDER BY price DESC
                   ) AS flag,
                   *
            FROM bronze.products_raw_messy
        ) AS t
        WHERE flag = 1;

        -- Calculate and display product loading duration
        SET @end_date = GETDATE();

        PRINT '   Status: SUCCESS';
        PRINT '   Duration: ' + CAST(DATEDIFF(SECOND, @start_date, @end_date) AS VARCHAR) + ' Seconds';


        -- ============================================================================
        -- ORDERS TABLE
        -- ============================================================================

        -- ---------------------------------------------------------------------
        -- 3. Load Order Transaction Details
        -- ---------------------------------------------------------------------
        -- Transformations:
        --     - Remove duplicate order records.
        --     - Keep the latest order record based on order date.
        --     - Convert order dates into DATE format.
        --     - Correct negative quantities using ABS().
        --     - Replace zero quantities with one.
        --     - Validate and correct unit prices.
        --     - Recalculate total amounts when missing or invalid.
        --     - Standardize order status values.

        SET @start_date = GETDATE();

        PRINT '';
        PRINT '>> Loading Table: silver.orders';

        -- Remove existing data before loading fresh data
        TRUNCATE TABLE silver.orders;

        -- Insert transformed order records
        INSERT INTO silver.orders (
            order_id,
            customer_id,
            product_id,
            order_date,
            quantity,
            unit_price,
            order_status,
            total_amount
        )
        SELECT order_id,
               customer_id,
               product_id,
               CASE
                   WHEN TRY_CONVERT(DATE, order_date, 23) IS NOT NULL
                       THEN TRY_CONVERT(DATE, order_date, 23)
                   WHEN TRY_CONVERT(DATE, order_date, 110) IS NOT NULL
                       THEN TRY_CONVERT(DATE, order_date, 110)
                   WHEN TRY_CONVERT(DATE, order_date, 111) IS NOT NULL
                       THEN TRY_CONVERT(DATE, order_date, 111)
                   WHEN TRY_CONVERT(DATE, order_date, 101) IS NOT NULL
                       THEN TRY_CONVERT(DATE, order_date, 101)
                   WHEN TRY_CONVERT(DATE, order_date, 103) IS NOT NULL
                       THEN TRY_CONVERT(DATE, order_date, 103)
               END AS order_date,

               CASE
                   WHEN quantity < 0 THEN ABS(quantity)
                   WHEN quantity = 0 THEN 1
                   ELSE quantity
               END AS quantity,

               CAST(
                   ROUND(
                       CASE
                           WHEN ABS(unit_price) = CASE
                               WHEN ABS(total_amount) = ABS(unit_price) *
                                   CASE
                                       WHEN quantity < 0 THEN ABS(quantity)
                                       WHEN quantity = 0 THEN 1
                                       ELSE quantity
                                   END
                                   THEN ABS(total_amount)
                               WHEN total_amount IS NULL
                                    OR total_amount = 0
                                   THEN ABS(unit_price) *
                                       CASE
                                           WHEN quantity < 0 THEN ABS(quantity)
                                           WHEN quantity = 0 THEN 1
                                           ELSE quantity
                                       END
                               ELSE total_amount
                           END / CASE
                               WHEN quantity < 0 THEN ABS(quantity)
                               WHEN quantity = 0 THEN 1
                               ELSE quantity
                           END
                           THEN ABS(unit_price)

                           WHEN unit_price IS NULL
                                OR unit_price <= 0
                               THEN CASE
                                   WHEN ABS(total_amount) = ABS(unit_price) *
                                       CASE
                                           WHEN quantity < 0 THEN ABS(quantity)
                                           WHEN quantity = 0 THEN 1
                                           ELSE quantity
                                       END
                                       THEN ABS(total_amount)
                                   WHEN total_amount IS NULL
                                        OR total_amount = 0
                                       THEN ABS(unit_price) *
                                           CASE
                                               WHEN quantity < 0 THEN ABS(quantity)
                                               WHEN quantity = 0 THEN 1
                                               ELSE quantity
                                           END
                                   ELSE total_amount
                               END / CASE
                                   WHEN quantity < 0 THEN ABS(quantity)
                                   WHEN quantity = 0 THEN 1
                                   ELSE quantity
                               END
                           ELSE unit_price
                       END,
                       2
                   ) AS DECIMAL(18, 2)
               ) AS unit_price,

               LOWER(TRIM(order_status)) AS order_status,

               CASE
                   WHEN ABS(total_amount) = ABS(unit_price) *
                       CASE
                           WHEN quantity < 0 THEN ABS(quantity)
                           WHEN quantity = 0 THEN 1
                           ELSE quantity
                       END
                       THEN ABS(total_amount)
                   WHEN total_amount IS NULL
                        OR total_amount = 0
                       THEN ABS(unit_price) *
                           CASE
                               WHEN quantity < 0 THEN ABS(quantity)
                               WHEN quantity = 0 THEN 1
                               ELSE quantity
                           END
                   ELSE total_amount
               END AS total_amount

        FROM (
            SELECT ROW_NUMBER() OVER (
                       PARTITION BY order_id
                       ORDER BY CASE
                           WHEN TRY_CONVERT(DATE, order_date, 23) IS NOT NULL
                               THEN TRY_CONVERT(DATE, order_date, 23)
                           WHEN TRY_CONVERT(DATE, order_date, 110) IS NOT NULL
                               THEN TRY_CONVERT(DATE, order_date, 110)
                           WHEN TRY_CONVERT(DATE, order_date, 111) IS NOT NULL
                               THEN TRY_CONVERT(DATE, order_date, 111)
                           WHEN TRY_CONVERT(DATE, order_date, 101) IS NOT NULL
                               THEN TRY_CONVERT(DATE, order_date, 101)
                           WHEN TRY_CONVERT(DATE, order_date, 103) IS NOT NULL
                               THEN TRY_CONVERT(DATE, order_date, 103)
                       END DESC
                   ) AS flag,
                   *
            FROM bronze.orders_raw_messy
        ) AS t
        WHERE flag = 1;

        -- Calculate and display order loading duration
        SET @end_date = GETDATE();

        PRINT '   Status: SUCCESS';
        PRINT '   Duration: ' + CAST(DATEDIFF(SECOND, @start_date, @end_date) AS VARCHAR) + ' Seconds';


        -- ============================================================================
        -- PAYMENTS TABLE
        -- ============================================================================

        -- ---------------------------------------------------------------------
        -- 4. Load Payment Information
        -- ---------------------------------------------------------------------
        -- Transformations:
        --     - Convert payment dates into DATE format.
        --     - Standardize payment methods and statuses.
        --     - Handle missing payment amounts.
        --     - Convert negative payment amounts into positive values.

        SET @start_date = GETDATE();

        PRINT '';
        PRINT '>> Loading Table: silver.payments';

        -- Remove existing data before loading fresh data
        TRUNCATE TABLE silver.payments;

        -- Insert cleaned and standardized payment records
        INSERT INTO silver.payments (
            payment_id,
            order_id,
            payment_date,
            payment_method,
            payment_status,
            amount
        )
        SELECT payment_id,
               order_id,
               CASE
                   WHEN TRY_CONVERT(DATE, payment_date, 23) IS NOT NULL
                       THEN TRY_CONVERT(DATE, payment_date, 23)
                   WHEN TRY_CONVERT(DATE, payment_date, 110) IS NOT NULL
                       THEN TRY_CONVERT(DATE, payment_date, 110)
                   WHEN TRY_CONVERT(DATE, payment_date, 111) IS NOT NULL
                       THEN TRY_CONVERT(DATE, payment_date, 111)
                   WHEN TRY_CONVERT(DATE, payment_date, 101) IS NOT NULL
                       THEN TRY_CONVERT(DATE, payment_date, 101)
                   WHEN TRY_CONVERT(DATE, payment_date, 103) IS NOT NULL
                       THEN TRY_CONVERT(DATE, payment_date, 103)
               END AS payment_date,
               LOWER(TRIM(payment_method)) AS payment_method,
               LOWER(TRIM(payment_status)) AS payment_status,
               CASE
                   WHEN amount IS NULL THEN 0
                   ELSE ABS(amount)
               END AS amount
        FROM bronze.payments_raw_messy;

        -- Calculate and display payment loading duration
        SET @end_date = GETDATE();

        PRINT '   Status: SUCCESS';
        PRINT '   Duration: ' + CAST(DATEDIFF(SECOND, @start_date, @end_date) AS VARCHAR) + ' Seconds';


        -- ============================================================================
        -- Batch Execution Summary
        -- ============================================================================

        -- Record the batch end time
        SET @batch_end_time = GETDATE();

        PRINT '';
        PRINT '=====================================================';
        PRINT '           SILVER LOADING SUMMARY                   ';
        PRINT '=====================================================';
        PRINT '   Status: SUCCESS';
        PRINT '   Total Execution Time: ' + CAST(DATEDIFF(SECOND, @batch_start_time, @batch_end_time) AS VARCHAR) + ' Seconds';
        PRINT '=====================================================';
        PRINT '          SILVER LAYER LOAD COMPLETED                ';
        PRINT '=====================================================';


    END TRY

    BEGIN CATCH

        -- ============================================================================
        -- Error Handling
        -- ============================================================================
        -- Capture and display error details if any operation fails.

        PRINT '';
        PRINT '=====================================================';
        PRINT '              SILVER LOADING FAILED                  ';
        PRINT '=====================================================';
        PRINT '   Error Message: ' + ERROR_MESSAGE();
        PRINT '   Error Number: ' + CAST(ERROR_NUMBER() AS VARCHAR);
        PRINT '   Error State: ' + CAST(ERROR_STATE() AS VARCHAR);
        PRINT '   Error Line: ' + CAST(ERROR_LINE() AS VARCHAR);
        PRINT '=====================================================';

    END CATCH
END;


-- ============================================================================
-- Execute Stored Procedure: silver.load_silver
-- ============================================================================
-- Execute the Silver layer loading process.

EXECUTE silver.load_silver;
