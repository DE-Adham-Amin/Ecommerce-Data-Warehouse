/*
===============================================================================
    Silver Layer - Data Quality Checks
===============================================================================
    Script Purpose:
        This script validates the quality, consistency, and accuracy of
        cleaned data stored in the Silver layer of the EcommerceDW database.
    Tables Tested:
        1. silver.customers
        2. silver.products
        3. silver.orders
        4. silver.payments
    Testing Categories:
        1. NULL Value Validation.
        2. Duplicate Records Validation.
        3. Empty and Whitespace Value Validation.
        4. Text Standardization Validation.
        5. Primary Key and ID Validation.
        6. Date Validation.
        7. Numeric Value Validation.
        8. Business Rules Validation.
    Important Notes:
        1. This script performs SELECT queries only.
        2. No data is inserted, updated, or deleted.
        3. Each validation query is designed to identify records
           that violate the tested data quality rule.
        4. Queries returning records require further investigation.
        5. Some validation results may represent business exceptions
           rather than actual data quality issues.
===============================================================================
*/
USE EcommerceDW;
GO
-- ============================================================================
-- 1. CUSTOMERS TABLE VALIDATION
-- ============================================================================
PRINT '=====================================================';
PRINT '          1. CUSTOMERS VALIDATION                    ';
PRINT '=====================================================';
-- 1.1 Check for NULL Values
-- Ensure all required customer attributes contain valid values.
SELECT *
FROM silver.customers
WHERE customer_id IS NULL
   OR customer_name IS NULL
   OR email IS NULL
   OR city IS NULL
   OR state IS NULL
   OR registration_date IS NULL;
-- 1.2 Check for Duplicate Customer IDs
-- Ensure each customer ID uniquely identifies one customer record.
SELECT customer_id, COUNT(*) AS duplicate_count
FROM silver.customers
GROUP BY customer_id
HAVING COUNT(*) > 1;
-- 1.3 Check for Empty or Whitespace Values
-- Identify customer attributes containing empty strings or spaces only.
SELECT *
FROM silver.customers
WHERE TRIM(customer_name) = ''
   OR TRIM(email) = ''
   OR TRIM(city) = ''
   OR TRIM(state) = '';
-- 1.4 Check Text Standardization
-- Ensure customer text attributes are trimmed and converted to lowercase.
SELECT *
FROM silver.customers
WHERE customer_name <> LOWER(TRIM(customer_name))
   OR email <> LOWER(TRIM(email))
   OR city <> LOWER(TRIM(city))
   OR state <> LOWER(TRIM(state));
-- 1.5 Check Invalid Customer IDs
-- Identify customer IDs containing zero or negative values.
SELECT *
FROM silver.customers
WHERE customer_id <= 0;
-- 1.6 Check Invalid Registration Dates
-- Identify customer registration dates occurring in the future.
SELECT *
FROM silver.customers
WHERE registration_date > CAST(GETDATE() AS DATE);
-- ============================================================================
-- 2. PRODUCTS TABLE VALIDATION
-- ============================================================================
PRINT '=====================================================';
PRINT '          2. PRODUCTS VALIDATION                     ';
PRINT '=====================================================';
-- 2.1 Check for NULL Values
-- Ensure all required product attributes contain valid values.
SELECT *
FROM silver.products
WHERE product_id IS NULL
   OR product_name IS NULL
   OR category IS NULL
   OR price IS NULL;
-- 2.2 Check for Duplicate Product IDs
-- Ensure each product ID uniquely identifies one product record.
SELECT product_id, COUNT(*) AS duplicate_count
FROM silver.products
GROUP BY product_id
HAVING COUNT(*) > 1;
-- 2.3 Check for Empty or Whitespace Values
-- Identify product names or categories containing empty strings or spaces only.
SELECT *
FROM silver.products
WHERE TRIM(product_name) = ''
   OR TRIM(category) = '';
-- 2.4 Check Text Standardization
-- Ensure product names and categories are trimmed and converted to lowercase.
SELECT *
FROM silver.products
WHERE product_name <> LOWER(TRIM(product_name))
   OR category <> LOWER(TRIM(category));
-- 2.5 Check Invalid Product IDs
-- Identify product IDs containing zero or negative values.
SELECT *
FROM silver.products
WHERE product_id <= 0;
-- 2.6 Check Negative Product Prices
-- Ensure product prices do not contain negative values.
SELECT *
FROM silver.products
WHERE price < 0;
-- ============================================================================
-- 3. ORDERS TABLE VALIDATION
-- ============================================================================
PRINT '=====================================================';
PRINT '          3. ORDERS VALIDATION                       ';
PRINT '=====================================================';
-- 3.1 Check for NULL Values
-- Ensure all required order attributes contain valid values.
SELECT *
FROM silver.orders
WHERE order_id IS NULL
   OR customer_id IS NULL
   OR product_id IS NULL
   OR order_date IS NULL
   OR quantity IS NULL
   OR unit_price IS NULL
   OR order_status IS NULL
   OR total_amount IS NULL;
-- 3.2 Check for Duplicate Order IDs
-- Ensure each order ID uniquely identifies one order record.
SELECT order_id, COUNT(*) AS duplicate_count
FROM silver.orders
GROUP BY order_id
HAVING COUNT(*) > 1;
-- 3.3 Check Invalid Order IDs
-- Identify order IDs containing zero or negative values.
SELECT *
FROM silver.orders
WHERE order_id <= 0;
-- 3.4 Check Invalid Customer and Product IDs
-- Ensure customer and product references contain positive IDs.
SELECT *
FROM silver.orders
WHERE customer_id <= 0
   OR product_id <= 0;
-- 3.5 Check Invalid Order Quantities
-- Ensure order quantities are greater than zero.
SELECT *
FROM silver.orders
WHERE quantity <= 0;
-- 3.6 Check Negative Unit Prices
-- Identify orders containing negative unit prices.
SELECT *
FROM silver.orders
WHERE unit_price < 0;
-- 3.7 Check Zero Unit Prices
-- Identify orders containing zero unit prices for further investigation.
SELECT *
FROM silver.orders
WHERE unit_price = 0;
-- 3.8 Check Negative Total Amounts
-- Ensure order total amounts do not contain negative values.
SELECT *
FROM silver.orders
WHERE total_amount < 0;
-- 3.9 Check Zero Total Amounts
-- Identify orders with zero total amounts for further investigation.
SELECT *
FROM silver.orders
WHERE total_amount = 0;
-- 3.10 Check Total Amount Calculation
-- Verify that total_amount equals quantity multiplied by unit_price.
-- Allow a tolerance of 0.01 for decimal precision differences.
SELECT *
FROM silver.orders
WHERE ABS(total_amount - (quantity * unit_price)) > 0.01;
-- 3.11 Check Future Order Dates
-- Identify orders with dates later than the current date.
SELECT *
FROM silver.orders
WHERE order_date > CAST(GETDATE() AS DATE);
-- 3.12 Check Order Status Standardization
-- Ensure order status values are trimmed and converted to lowercase.
SELECT *
FROM silver.orders
WHERE order_status <> LOWER(TRIM(order_status));
-- 3.13 Check Empty Order Status
-- Identify orders with empty or whitespace-only status values.
SELECT *
FROM silver.orders
WHERE TRIM(order_status) = '';
-- ============================================================================
-- 4. PAYMENTS TABLE VALIDATION
-- ============================================================================
PRINT '=====================================================';
PRINT '          4. PAYMENTS VALIDATION                     ';
PRINT '=====================================================';
-- 4.1 Check for NULL Values
-- Ensure all required payment attributes contain valid values.
SELECT *
FROM silver.payments
WHERE payment_id IS NULL
   OR order_id IS NULL
   OR payment_date IS NULL
   OR payment_method IS NULL
   OR payment_status IS NULL
   OR amount IS NULL;
-- 4.2 Check for Duplicate Payment IDs
-- Ensure each payment ID uniquely identifies one payment record.
SELECT payment_id, COUNT(*) AS duplicate_count
FROM silver.payments
GROUP BY payment_id
HAVING COUNT(*) > 1;
-- 4.3 Check Invalid Payment IDs
-- Identify payment IDs containing zero or negative values.
SELECT *
FROM silver.payments
WHERE payment_id <= 0;
-- 4.4 Check Invalid Order IDs
-- Identify payment records containing zero or negative order IDs.
SELECT *
FROM silver.payments
WHERE order_id <= 0;
-- 4.5 Check Negative Payment Amounts
-- Ensure payment amounts do not contain negative values.
SELECT *
FROM silver.payments
WHERE amount < 0;
-- 4.6 Check Payment Text Standardization
-- Ensure payment methods and statuses are trimmed and converted to lowercase.
SELECT *
FROM silver.payments
WHERE payment_method <> LOWER(TRIM(payment_method))
   OR payment_status <> LOWER(TRIM(payment_status));
-- 4.7 Check Empty Payment Methods and Statuses
-- Identify payment records with empty or whitespace-only text values.
SELECT *
FROM silver.payments
WHERE TRIM(payment_method) = ''
   OR TRIM(payment_status) = '';
-- ============================================================================
-- END OF SILVER DATA QUALITY CHECKS
-- ============================================================================
PRINT '=====================================================';
PRINT '       SILVER DATA QUALITY CHECKS COMPLETED          ';
PRINT '=====================================================';
