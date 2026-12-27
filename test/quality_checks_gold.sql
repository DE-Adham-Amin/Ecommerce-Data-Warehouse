/*
===============================================================================
Gold Layer - Quality Checks
===============================================================================
Script Purpose:
    This script performs quality checks to validate the integrity,
    consistency, and accuracy of the Gold Layer.
    These checks ensure:
    - Uniqueness of surrogate keys in dimension views.
    - Uniqueness of dates in the date dimension.
    - Referential integrity between fact and dimension views.
    - Validation of fact table relationships.
Views:
    1. gold.dim_customers
    2. gold.dim_products
    3. gold.dim_date
    4. gold.fact_sales
    5. gold.fact_payments
Usage Notes:
    - Investigate and resolve any discrepancies found during the checks.
    - All checks are expected to return no results unless otherwise stated.
===============================================================================
*/
-- ============================================================================
-- 1. Checking gold.dim_customers
-- ============================================================================
-- Check for Uniqueness of Customer Key
-- Expectation: No results.
SELECT customer_key,
       COUNT(*) AS duplicate_count
FROM gold.dim_customers
GROUP BY customer_key
HAVING COUNT(*) > 1;
-- ============================================================================
-- 2. Checking gold.dim_products
-- ============================================================================
-- Check for Uniqueness of Product Key
-- Expectation: No results.
SELECT product_key,
       COUNT(*) AS duplicate_count
FROM gold.dim_products
GROUP BY product_key
HAVING COUNT(*) > 1;
-- ============================================================================
-- 3. Checking gold.dim_date
-- ============================================================================
-- Check for Uniqueness of Date Key
-- Expectation: No results.
SELECT date_key,
       COUNT(*) AS duplicate_count
FROM gold.dim_date
GROUP BY date_key
HAVING COUNT(*) > 1;
-- Check for Duplicate Full Dates
-- Expectation: No results.
SELECT full_date,
       COUNT(*) AS duplicate_count
FROM gold.dim_date
GROUP BY full_date
HAVING COUNT(*) > 1;
-- ============================================================================
-- 4. Checking gold.fact_sales
-- ============================================================================
-- Check Referential Integrity Between Fact and Dimensions
-- Expectation: No results.
SELECT f.*
FROM gold.fact_sales AS f
LEFT JOIN gold.dim_customers AS c
    ON f.customer_key = c.customer_key
LEFT JOIN gold.dim_products AS p
    ON f.product_key = p.product_key
LEFT JOIN gold.dim_date AS d
    ON f.date_key = d.date_key
WHERE c.customer_key IS NULL
   OR p.product_key IS NULL
   OR d.date_key IS NULL;
-- ============================================================================
-- 5. Checking gold.fact_payments
-- ============================================================================
-- Check Referential Integrity Between Payments and Dimensions
-- Expectation: No results.
SELECT f.*
FROM gold.fact_payments AS f
LEFT JOIN gold.dim_customers AS c
    ON f.customer_key = c.customer_key
LEFT JOIN gold.dim_date AS d
    ON f.date_key = d.date_key
WHERE c.customer_key IS NULL
   OR d.date_key IS NULL;
-- ============================================================================
-- 6. Checking gold.fact_sales
-- ============================================================================
-- Check for NULL Measures
-- Expectation: No results.
SELECT *
FROM gold.fact_sales
WHERE quantity IS NULL
   OR price IS NULL
   OR sales_amount IS NULL;
-- ============================================================================
-- 7. Checking gold.fact_payments
-- ============================================================================
-- Check for NULL Payment Amount
-- Expectation: No results.
SELECT *
FROM gold.fact_payments
WHERE amount IS NULL;
-- ============================================================================
-- 8. Checking gold.fact_sales
-- ============================================================================
-- Check for Invalid Sales Values
-- Expectation: No results.
SELECT *
FROM gold.fact_sales
WHERE quantity <= 0
   OR price < 0
   OR sales_amount < 0;
-- ============================================================================
-- 9. Checking gold.fact_payments
-- ============================================================================
-- Check for Invalid Payment Amounts
-- Expectation: No results.
SELECT *
FROM gold.fact_payments
WHERE amount < 0;
