/*
===============================================================================
    Create Silver Layer Tables
===============================================================================
    Script Purpose:
        This script creates the cleaned and transformed tables inside
        the Silver schema of the EcommerceDW database.
    Silver Layer Purpose:
        The Silver layer stores cleaned, standardized, and validated data
        transferred from the Bronze layer.
    Tables Created:
    1. silver.payments
       Stores cleaned order payment information, including payment method,
       payment status, payment date, and payment amount.
    2. silver.customer
       Stores cleaned customer information, including customer name,
       email, location, and registration date.
    3. silver.erp_px_cat_g1v2
       Stores cleaned product information, including product name,
       category, and price.
    4. silver.erp_loc_a101
       Stores cleaned order information, including customer, product,
       order date, quantity, pricing, and order status.
    WARNING:
        All existing tables listed in this script are dropped and recreated.
        This permanently deletes their existing data.
    Notes:
        1. All tables include a dwh_create_date column.
        2. The dwh_create_date column uses a DEFAULT constraint to
           automatically record the insertion timestamp.
        3. Tables are created without primary key constraints.
        4. Data types are defined to store transformed and cleaned data.
        5. Data quality issues are handled during the transformation
           process from Bronze to Silver.
===============================================================================
*/
-- ============================================================================
-- SILVER LAYER TABLES
-- ============================================================================
-- ============================================================================
-- 1. Create Payments Table
-- ============================================================================
-- Stores cleaned payment information for customer orders.
-- Drop the table if it already exists
IF OBJECT_ID('silver.payments', 'U') IS NOT NULL
    DROP TABLE silver.payments;
CREATE TABLE silver.payments (
    payment_id      INT,
    order_id        INT,
    payment_date    DATE,
    payment_method  NVARCHAR(50),
    payment_status  NVARCHAR(50),
    amount          DECIMAL(10, 2),
    dwh_create_date DATETIME2 DEFAULT GETDATE()
);
-- ============================================================================
-- 2. Create Customers Table
-- ============================================================================
-- Stores cleaned customer information and registration details.
-- Drop the table if it already exists
IF OBJECT_ID('silver.customer', 'U') IS NOT NULL
    DROP TABLE silver.customer;
CREATE TABLE silver.customer (
    customer_id       INT,
    customer_name     NVARCHAR(50),
    email             NVARCHAR(50),
    city              NVARCHAR(50),
    state             NVARCHAR(50),
    registration_date DATE,
    dwh_create_date   DATETIME2 DEFAULT GETDATE()
);
-- ============================================================================
-- 3. Create Products Table
-- ============================================================================
-- Stores cleaned product information, including product names,
-- categories, and prices.
-- Drop the table if it already exists
IF OBJECT_ID('silver.product', 'U') IS NOT NULL
    DROP TABLE silver.product;
CREATE TABLE silver.product (
    product_id      INT,
    product_name    NVARCHAR(50),
    category        NVARCHAR(50),
    price           DECIMAL(10, 2),
    dwh_create_date DATETIME2 DEFAULT GETDATE()
);
-- ============================================================================
-- 4. Create Orders Table
-- ============================================================================
-- Stores cleaned order transaction details, including customer and
-- product references, order dates, quantities, and pricing information.
-- Drop the table if it already exists
IF OBJECT_ID('silver.orders', 'U') IS NOT NULL
    DROP TABLE silver.orders;
CREATE TABLE silver.orders (
    order_id        INT,
    customer_id     INT,
    product_id      INT,
    order_date      DATE,
    quantity        INT,
    unit_price      DECIMAL(10, 2),
    order_status    NVARCHAR(50),
    total_amount    DECIMAL(10, 2),
    dwh_create_date DATETIME2 DEFAULT GETDATE()
);
