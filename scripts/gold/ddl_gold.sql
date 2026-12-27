/*
===============================================================================
    Gold Layer - Dimension and Fact Views
===============================================================================
    Script Purpose:
        Create the Gold Layer views that represent the Star Schema
        for analytical and reporting purposes.
    Views:
        1. gold.dim_customers
        2. gold.dim_products
        3. gold.dim_date
        4. gold.fact_sales
        5. gold.fact_payments
    Architecture:
        - Dimension Views: Customers, Products, and Date.
        - Fact Views: Sales and Payments.
    Notes:
        - Surrogate keys are generated using ROW_NUMBER().
        - DISTINCT is used to eliminate duplicate dates.
        - LEFT JOINs preserve fact records even when matching
          dimension data is missing.
===============================================================================
*/
-- ============================================================================
-- 1. Create Customer Dimension
-- ============================================================================
-- Purpose:
--     Provide customer information for analytical purposes.
--
-- Transformations:
--     - Generate a surrogate customer key.
--     - Include customer name and contact information.
--     - Include customer location.
--     - Include customer registration date.
-- ============================================================================
CREATE OR ALTER VIEW gold.dim_customers
AS
SELECT ROW_NUMBER() OVER (ORDER BY customer_id) AS customer_key,
       customer_id AS customer_id,
       customer_name AS customer_name,
       city AS customer_city,
       email AS customer_email,
       registration_date AS registration_date
FROM   silver.customers;
GO
-- ============================================================================
-- 2. Create Product Dimension
-- ============================================================================
-- Purpose:
--     Provide product information for analytical purposes.
--
-- Transformations:
--     - Generate a surrogate product key.
--     - Include product name and category.
--     - Include product price.
-- ============================================================================
CREATE OR ALTER VIEW gold.dim_products
AS
SELECT ROW_NUMBER() OVER (ORDER BY product_id) AS product_key,
       product_id AS product_id,
       product_name AS product_name,
       category AS category,
       price AS price
FROM   silver.products;
GO
-- ============================================================================
-- 3. Create Date Dimension
-- ============================================================================
-- Purpose:
--     Provide date attributes for time-based analysis.
--
-- Transformations:
--     - Generate a surrogate date key.
--     - Eliminate duplicate dates.
--     - Extract day, month, month name, quarter, and year.
-- ============================================================================
CREATE OR ALTER VIEW gold.dim_date
AS
WITH distinct_dates AS
(
    SELECT DISTINCT order_date
    FROM silver.orders
    WHERE order_date IS NOT NULL
)
SELECT ROW_NUMBER() OVER (ORDER BY order_date) AS date_key,
       order_date AS full_date,
       DAY(order_date) AS day,
       MONTH(order_date) AS month,
       DATENAME(MONTH, order_date) AS month_name,
       DATEPART(QUARTER, order_date) AS quarter,
       YEAR(order_date) AS year
FROM distinct_dates;
GO
-- ============================================================================
-- 4. Create Sales Fact
-- ============================================================================
-- Purpose:
--     Create the central fact view containing sales transactions.
--
-- Transformations:
--     - Connect sales transactions with customer dimension.
--     - Connect sales transactions with product dimension.
--     - Connect sales transactions with date dimension.
--     - Replace natural keys with dimension surrogate keys.
--
-- Measures:
--     - sales_amount
--     - quantity
--     - price
--
-- Foreign Keys:
--     - product_key
--     - customer_key
--     - date_key
-- ============================================================================
CREATE OR ALTER VIEW gold.fact_sales
AS
SELECT o.order_id AS order_id,
       d.date_key AS date_key,
       c.customer_key AS customer_key,
       p.product_key AS product_key,
       o.quantity AS quantity,
       o.unit_price AS price,
       o.total_amount AS sales_amount
FROM   silver.orders AS o
       LEFT OUTER JOIN
       gold.dim_customers AS c
       ON o.customer_id = c.customer_id
       LEFT OUTER JOIN
       gold.dim_products AS p
       ON o.product_id = p.product_id
       LEFT OUTER JOIN
       gold.dim_date AS d
       ON o.order_date = d.full_date;
GO
-- ============================================================================
-- 5. Create Payments Fact
-- ============================================================================
-- Purpose:
--     Create a fact view containing payment transactions.
--
-- Transformations:
--     - Connect payment transactions with orders.
--     - Connect payments with customer dimension.
--     - Connect payments with date dimension.
--     - Include payment method and payment status.
--     - Use the actual payment amount for payment analysis.
--
-- Measures:
--     - amount
--
-- Foreign Keys:
--     - customer_key
--     - date_key
-- ============================================================================
CREATE OR ALTER VIEW gold.fact_payments
AS
SELECT o.order_id AS order_id,
       c.customer_key AS customer_key,
       d.date_key AS date_key,
       p.payment_method AS payment_method,
       p.payment_status AS payment_status,
       p.amount AS amount
FROM   silver.payments AS p
       LEFT OUTER JOIN
       silver.orders AS o
       ON p.order_id = o.order_id
       LEFT OUTER JOIN
       gold.dim_customers AS c
       ON o.customer_id = c.customer_id
       LEFT OUTER JOIN
       gold.dim_date AS d
       ON o.order_date = d.full_date;
GO
