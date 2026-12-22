/*
    Create Bronze Layer Tables
    ==========================

    Script Purpose:
    This script creates the source tables inside the Bronze schema
    of the EcommerceDW database.

    The Bronze layer stores raw data ingested from the
    E-Commerce dataset without applying any data cleaning
    or transformations.

    Tables Created:

    1. bronze.customers_raw_messy - Stores raw customer information.
    2. bronze.orders_raw_messy - Stores raw order transaction details.
    3. bronze.products_raw_messy - Stores raw product information.
    4. bronze.payments_raw_messy - Stores raw payment transaction details.

    WARNING:
    All Bronze tables are dropped and recreated if they already exist.
    This permanently deletes their existing data.

    Note:
    These tables are designed to preserve the original source data,
    including NULL values, duplicates, inconsistent formats,
    and potential data quality issues.
*/
USE EcommerceDW;


GO
-- =====================================================
-- E-COMMERCE SOURCE TABLES
-- =====================================================
-- =====================================================
-- 1. Create Customers Table
-- =====================================================
-- Check if the table already exists and drop it if it does
IF OBJECT_ID('bronze.customers_raw_messy', 'U') IS NOT NULL
    DROP TABLE bronze.customers_raw_messy;

-- Create the Customers table
CREATE TABLE bronze.customers_raw_messy (
    customer_id       INT          ,
    customer_name     NVARCHAR (50),
    email             NVARCHAR (50),
    city              NVARCHAR (50),
    state             NVARCHAR (50),
    registration_date NVARCHAR (50)
);


GO
-- =====================================================
-- 2. Create Orders Table
-- =====================================================
IF OBJECT_ID('bronze.orders_raw_messy', 'U') IS NOT NULL
    DROP TABLE bronze.orders_raw_messy;

-- Create the Orders table
CREATE TABLE bronze.orders_raw_messy (
    order_id     INT            ,
    customer_id  INT            ,
    product_id   INT            ,
    order_date   NVARCHAR (50)  ,
    quantity     INT            ,
    unit_price   DECIMAL (10, 2),
    order_status NVARCHAR (50)  ,
    total_amount DECIMAL (10, 2)
);


GO
-- =====================================================
-- 3. Create Products Table
-- =====================================================
IF OBJECT_ID('bronze.products_raw_messy', 'U') IS NOT NULL
    DROP TABLE bronze.products_raw_messy;

-- Create the Products table
CREATE TABLE bronze.products_raw_messy (
    product_id   INT            ,
    product_name NVARCHAR (50)  ,
    category     NVARCHAR (50)  ,
    price        DECIMAL (10, 2)
);


GO
-- =====================================================
-- 4. Create Order Payments Table
-- =====================================================
IF OBJECT_ID('bronze.payments_raw_messy', 'U') IS NOT NULL
    DROP TABLE bronze.payments_raw_messy;

-- Create the Order Payments table
CREATE TABLE bronze.payments_raw_messy (
    payment_id     INT            ,
    order_id       INT            ,
    payment_date   NVARCHAR (50)  ,
    payment_method NVARCHAR (50)  ,
    payment_status NVARCHAR (50)  ,
    amount         NUMERIC (10, 2)
);
