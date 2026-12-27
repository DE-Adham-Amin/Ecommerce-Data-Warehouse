# E-Commerce Data Warehouse on SQL Server

![SQL Server](https://img.shields.io/badge/SQL%20Server-2016%20SP1%2B-CC2927?logo=microsoftsqlserver&logoColor=white)
![T-SQL](https://img.shields.io/badge/T--SQL-100%25-4479A1)
![Architecture](https://img.shields.io/badge/Architecture-Medallion%20(Bronze%2FSilver%2FGold)-blueviolet)
![License](https://img.shields.io/badge/License-MIT-green)

An end-to-end, batch-oriented data warehouse for an e-commerce business, built entirely in T-SQL on Microsoft SQL Server. Four deliberately messy CSV extracts (customers, products, orders, payments) are ingested into a **Bronze** layer, cleaned and standardised in a **Silver** layer, and modelled into a **Gold** star schema (three dimensions, two fact views) that is ready for reporting.

Every step is a version-controlled SQL script, the pipeline is fully re-runnable, and each layer is followed by a data-quality check script.

---

## Table of Contents

- [1. Project Overview](#1-project-overview)
- [2. Key Features](#2-key-features)
- [3. Technologies and Tools](#3-technologies-and-tools)
- [4. Data Warehouse Architecture](#4-data-warehouse-architecture)
- [5. Data Sources and Data Flow](#5-data-sources-and-data-flow)
- [6. Data Engineering Workflow](#6-data-engineering-workflow)
- [7. Data Model and Schema Design](#7-data-model-and-schema-design)
- [8. ETL and ELT Pipeline](#8-etl-and-elt-pipeline)
- [9. Data Quality and Validation](#9-data-quality-and-validation)
- [10. Project Structure](#10-project-structure)
- [11. Installation and Setup](#11-installation-and-setup)
- [12. How to Run the Project](#12-how-to-run-the-project)
- [13. Sample SQL Queries and Use Cases](#13-sample-sql-queries-and-use-cases)
- [14. Screenshots and Diagrams](#14-screenshots-and-diagrams)
- [15. Current Limitations](#15-current-limitations)
- [16. Future Improvements](#16-future-improvements)
- [17. Author](#17-author)
- [License](#license)

---

## 1. Project Overview

The source data arrives as four flat files that look like a production export pulled from a transactional system: dates come in several different string formats, the same customer or order can appear more than once, quantities and amounts carry negative signs, prices are occasionally missing or zero, and text values mix upper and lower case with stray whitespace.

The goal of the project is to take that raw, unreliable input and turn it into a dimensional model an analyst can query without knowing any of those details: a single, typed, deduplicated set of facts joined to clean, conformed dimensions.

**Business objectives**

| Objective | How the warehouse addresses it |
| --- | --- |
| One trusted reporting model for sales and payments | `gold.fact_sales` and `gold.fact_payments` share the customer and date dimensions, so revenue and cash can be compared on the same keys |
| Remove the cost of manual spreadsheet cleaning | All cleaning rules live in one stored procedure (`silver.load_silver`) and run the same way on every load |
| Consistent, typed records across sources | Dates stored as `DATE`, money as `DECIMAL`, text trimmed and lower-cased, duplicates collapsed on the business key |
| Sliceable by customer, product and time | Three dimension views with surrogate keys and a date dimension carrying day, month, month name, quarter and year |
| Reproducible, re-runnable loads | Every DDL script drops and recreates its objects; every load truncates before inserting, so a run can be repeated safely |
| Confidence in the output | 42 validation queries across the Silver and Gold layers, each written so that an empty result means the rule passed |

**Scope.** Batch only, single source system, full refresh on every run, SQL Server only. There is no streaming, no incremental or CDC load, and no slowly changing dimension history. These are deliberate scope limits and are listed again in [Current Limitations](#15-current-limitations).

## 2. Key Features

- **Three-layer Medallion architecture** (`bronze` → `silver` → `gold`) inside one database, `EcommerceDW`, with one schema per layer.
- **Set-based ingestion** from CSV to Bronze using `BULK INSERT` with header skipping and table locking, wrapped in a stored procedure (`bronze.load_bronze`).
- **In-database transformation** in `silver.load_silver`: multi-format date parsing, deduplication with `ROW_NUMBER()`, text standardisation, and repair of inconsistent quantities, unit prices and totals.
- **Star schema in Gold** as five views: `dim_customers`, `dim_products`, `dim_date`, `fact_sales`, `fact_payments`, with `ROW_NUMBER()` surrogate keys.
- **Idempotent by design**: re-running any script converges to the same state instead of appending duplicates.
- **Layer-aware load logging**: each procedure prints per-table status and duration plus a batch summary, and captures errors with `TRY...CATCH` (Bronze re-raises with `THROW`).
- **Two data-quality suites**: `test/test_silver_layer.sql` for the cleaned layer and `test/quality_checks_gold.sql` for key uniqueness, referential integrity and measure validity.

## 3. Technologies and Tools

| Purpose | Technology | Where it is used |
| --- | --- | --- |
| Database engine | Microsoft SQL Server 2016 SP1 or later (`CREATE OR ALTER` requires it); the setup example uses the 2022 Linux image | Hosts `EcommerceDW` and all three schemas |
| Language | T-SQL | 100% of the implementation; no Python, no external framework |
| Ingestion | `BULK INSERT` | `scripts/bronze/done_bronze_layer.sql` |
| Transformation | `INSERT ... SELECT` with `TRY_CONVERT`, `ROW_NUMBER()`, `TRIM`, `LOWER`, `ABS` | `scripts/silver/silver_load.sql` |
| Presentation | Views with `CREATE OR ALTER VIEW` | `scripts/gold/ddl_gold.sql` |
| Client tooling | `sqlcmd`, SSMS or Azure Data Studio (any SQL Server client) | Running the scripts |
| Runtime | SQL Server on Linux in a Docker container (the load paths assume it) | File locations under `/var/opt/mssql/datasets` |

No orchestration tool, no CI pipeline, no Python or dbt layer, and no third-party dependencies are used. The repository contains SQL only.

## 4. Data Warehouse Architecture

```mermaid
flowchart LR
    subgraph SRC["Source (CSV files)"]
        C1[customers_raw_messy.csv]
        C2[products_raw_messy.csv]
        C3[orders_raw_messy.csv]
        C4[payments_raw_messy.csv]
    end

    subgraph B["bronze schema: raw copies"]
        B1[customers_raw_messy]
        B2[products_raw_messy]
        B3[orders_raw_messy]
        B4[payments_raw_messy]
    end

    subgraph S["silver schema: cleaned tables"]
        S1[customers]
        S2[products]
        S3[orders]
        S4[payments]
    end

    subgraph G["gold schema: star schema views"]
        G1[dim_customers]
        G2[dim_products]
        G3[dim_date]
        G4[fact_sales]
        G5[fact_payments]
    end

    C1 --> B1 --> S1 --> G1
    C2 --> B2 --> S2 --> G2
    C3 --> B3 --> S3 --> G3
    C3 --> B3 --> S3 --> G4
    C4 --> B4 --> S4 --> G5
    G1 --> G4
    G2 --> G4
    G3 --> G4
    G1 --> G5
    G3 --> G5
```

| Layer | Object type | Materialised | Purpose | Script |
| --- | --- | --- | --- | --- |
| Bronze | Tables | Yes | Byte-for-byte copy of the source files, all columns loosely typed (`NVARCHAR(50)` for dates) | `scripts/bronze/ddl_bronze.sql`, `scripts/bronze/done_bronze_layer.sql` |
| Silver | Tables | Yes | Cleaned, typed, deduplicated records with an audit column `dwh_create_date` | `scripts/silver/ddl_silver.sql`, `scripts/silver/silver_load.sql` |
| Gold | Views | No (computed on read) | Dimensional model with surrogate keys for reporting | `scripts/gold/ddl_gold.sql` |

Because Gold objects are views, there is no separate load step: the star schema always reflects the current Silver tables. The trade-off is that every Gold query re-runs the joins and the `ROW_NUMBER()` window functions (see [Current Limitations](#15-current-limitations)).

## 5. Data Sources and Data Flow

All four sources are CSV files with a header row, comma-delimited, read by the server from a local directory (not from the repository).

| Source file | Bronze table | Silver table | Gold target | Grain |
| --- | --- | --- | --- | --- |
| `customers_raw_messy.csv` | `bronze.customers_raw_messy` | `silver.customers` | `gold.dim_customers` | One row per customer |
| `products_raw_messy.csv` | `bronze.products_raw_messy` | `silver.products` | `gold.dim_products` | One row per product |
| `orders_raw_messy.csv` | `bronze.orders_raw_messy` | `silver.orders` | `gold.fact_sales`, `gold.dim_date` | One row per order line |
| `payments_raw_messy.csv` | `bronze.payments_raw_messy` | `silver.payments` | `gold.fact_payments` | One row per payment |

**Flow, step by step**

1. The CSV files are placed in the directory the server can read. The Bronze procedure expects them under `/var/opt/mssql/datasets/`.
2. `bronze.load_bronze` truncates each Bronze table and bulk-loads its file with `FIRSTROW = 2` (skip header), `FIELDTERMINATOR = ','` and `TABLOCK`.
3. `silver.load_silver` truncates each Silver table and re-inserts from Bronze, applying the cleaning rules in the same statement.
4. `gold.ddl_gold.sql` creates or replaces the five views over Silver.
5. The two test scripts query Silver and Gold and print any rows that break a rule.

Nothing is pushed back to the source system; the flow is one-directional.

## 6. Data Engineering Workflow

| # | Step | Script | What happens | Safe to re-run |
| --- | --- | --- | --- | --- |
| 1 | Create the database and schemas | `scripts/database_initialization.sql` | Drops `EcommerceDW` if it exists, recreates it, creates `bronze`, `silver`, `gold` | Yes, but it deletes all data |
| 2 | Create Bronze tables | `scripts/bronze/ddl_bronze.sql` | Drops and recreates the four raw tables | Yes, deletes Bronze data |
| 3 | Load Bronze | `scripts/bronze/done_bronze_layer.sql` | Creates `bronze.load_bronze` and executes it at the end of the script | Yes, truncates first |
| 4 | Create Silver tables | `scripts/silver/ddl_silver.sql` | Drops and recreates the four cleaned tables | Yes, deletes Silver data |
| 5 | Load and transform Silver | `scripts/silver/silver_load.sql` | Creates `silver.load_silver` and executes it at the end of the script | Yes, truncates first |
| 6 | Create Gold views | `scripts/gold/ddl_gold.sql` | Creates or replaces the three dimensions and two facts | Yes |
| 7 | Validate Silver | `test/test_silver_layer.sql` | Runs the Silver rule set (read-only) | Yes |
| 8 | Validate Gold | `test/quality_checks_gold.sql` | Runs the Gold rule set (read-only) | Yes |

Steps 3 and 5 both create a procedure and call it on the final line, so running the script is the same as running the load.

## 7. Data Model and Schema Design

The Gold layer is a star schema with two fact views sharing two conformed dimensions and one date dimension.

| View | Type | Grain | Key | Columns |
| --- | --- | --- | --- | --- |
| `gold.dim_customers` | Dimension | One row per customer | `customer_key` (surrogate), `customer_id` (natural) | `customer_name`, `customer_city`, `customer_email`, `registration_date` |
| `gold.dim_products` | Dimension | One row per product | `product_key` (surrogate), `product_id` (natural) | `product_name`, `category`, `price` |
| `gold.dim_date` | Dimension | One row per distinct order date | `date_key` (surrogate), `full_date` | `day`, `month`, `month_name`, `quarter`, `year` |
| `gold.fact_sales` | Fact | One row per order | `order_id` | `date_key`, `customer_key`, `product_key`, `quantity`, `price`, `sales_amount` |
| `gold.fact_payments` | Fact | One row per payment | `order_id` (no own surrogate key) | `customer_key`, `date_key`, `payment_method`, `payment_status`, `amount` |

**Design decisions**

- **Surrogate keys** are generated with `ROW_NUMBER() OVER (ORDER BY <natural key>)` in each dimension view. They are stable as long as the underlying Silver rows do not change, which is acceptable for a full-refresh warehouse.
- **Natural keys are kept** alongside the surrogate keys so facts can still be traced back to the source identifiers.
- **`dim_date` is derived from the data**, not from a calendar generator: it takes the distinct non-null `order_date` values in `silver.orders`. There is therefore no row for a date with no orders.
- **Facts use `LEFT JOIN`** to every dimension, so an order whose customer or product is missing still appears in the fact with a `NULL` key rather than disappearing. The Gold quality checks exist partly to surface those rows.
- **`dim_customers` does not expose `state`**, even though `silver.customers` holds it, and **`fact_sales` does not expose `order_status`**. Both are available in Silver if a report needs them.
- **No primary, foreign key or unique constraints** are declared in any layer. Uniqueness is enforced by the load logic and verified by the test scripts instead.

## 8. ETL and ELT Pipeline

The project is a hybrid: extract and load happen in the database (EL) at Bronze, and all transformation happens in the database (T) between Bronze and Silver.

| Stage | Pattern | Implementation |
| --- | --- | --- |
| Extract + Load | EL | `BULK INSERT` from CSV straight into Bronze tables, no casting or cleaning |
| Transform | T | `INSERT INTO silver.* SELECT ... FROM bronze.*` with parsing, deduplication and repair rules |
| Present | T | `CREATE OR ALTER VIEW gold.*` projecting the star schema over Silver |

**Transformation rules applied between Bronze and Silver**

| Entity | Rule | Implementation |
| --- | --- | --- |
| Customers | Keep one row per `customer_id` | `ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY registration_date)`, keeps `flag = 1` |
| Customers | Standardise text | `LOWER(TRIM(...))` on name and email |
| Customers | Replace missing location | `CASE WHEN city IS NULL THEN 'N/A'` (same for `state`) |
| Customers | Parse the registration date | `TRY_CONVERT(DATE, ..., 23)`, then 110, 111, 101, 103 |
| Products | Keep one row per `product_id` | `ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY price DESC)` |
| Products | Standardise text, fill gaps | `LOWER(TRIM(...))`; `NULL` category becomes `'N/A'`; `NULL` price becomes `0` |
| Orders | Keep one row per `order_id`, latest date wins | `ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY <parsed order_date> DESC)` |
| Orders | Parse the order date | Same five-style `TRY_CONVERT` chain |
| Orders | Repair quantity | Negative becomes `ABS(quantity)`; zero becomes `1` |
| Orders | Repair unit price | Derived from `total_amount / quantity` when the price is missing, zero or negative, and cross-checked against the total |
| Orders | Repair total amount | Recomputed as `unit_price * quantity` when it is missing, zero, or consistent with the unit price but signed |
| Orders | Standardise status | `LOWER(TRIM(order_status))` |
| Payments | Parse the payment date | Same five-style `TRY_CONVERT` chain |
| Payments | Standardise text | `LOWER(TRIM(...))` on method and status |
| Payments | Repair amount | `NULL` becomes `0`; negatives become `ABS(amount)` |

The full rule-by-rule explanation, including the exact price and total algebra, is in [docs/PROJECT_DOCUMENTATION.md](docs/PROJECT_DOCUMENTATION.md#6-data-transformation-logic).

## 9. Data Quality and Validation

Two read-only scripts hold the validation rules. Each query is written so that **returning rows means a problem**; an empty result set is a pass.

| Script | Layer | Checks |
| --- | --- | --- |
| `test/test_silver_layer.sql` | Silver | Null required fields, duplicate business keys, empty or whitespace text, text standardisation, non-positive IDs, future dates, negative or zero quantities and prices, `total_amount` versus `quantity * unit_price` (0.01 tolerance), status standardisation |
| `test/quality_checks_gold.sql` | Gold | Surrogate key uniqueness in all three dimensions, duplicate `full_date` in `dim_date`, referential integrity from both facts to their dimensions, null measures, and invalid (negative or zero) measures |

These are manual checks: they are plain `SELECT` statements with `PRINT` headers and no assertions, no expected-result comparison and no CI job. Running them and reading the output is a human step. That limitation, and what an automated version would need, is covered in [Current Limitations](#15-current-limitations) and [Future Improvements](#16-future-improvements).

## 10. Project Structure

```text
Ecommerce-Data-Warehouse/
├── LICENSE
├── README.md
├── docs/
│   └── PROJECT_DOCUMENTATION.md      # Detailed technical documentation (this repo's deep dive)
├── scripts/
│   ├── database_initialization.sql   # Creates EcommerceDW and the bronze/silver/gold schemas
│   ├── bronze/
│   │   ├── ddl_bronze.sql            # Raw tables: customers, products, orders, payments
│   │   └── done_bronze_layer.sql     # bronze.load_bronze: BULK INSERT from CSV + execution
│   ├── silver/
│   │   ├── ddl_silver.sql            # Cleaned tables with typed columns and dwh_create_date
│   │   └── silver_load.sql           # silver.load_silver: cleaning, dedup, repair + execution
│   └── gold/
│       └── ddl_gold.sql              # 3 dimension views + 2 fact views (star schema)
└── test/
    ├── test_silver_layer.sql         # Silver data-quality rules
    └── quality_checks_gold.sql       # Gold key, integrity and measure checks
```

The repository contains no data files. The CSVs are an external input (see the next section).

## 11. Installation and Setup

**Prerequisites**

- SQL Server 2016 SP1 or later, on Linux (container) or Windows. The load script hard-codes Linux-style file paths, so a Linux container is the intended runtime; the example below uses the 2022 image.
- A SQL client: `sqlcmd`, SQL Server Management Studio, or Azure Data Studio.
- The four CSV extracts: `customers_raw_messy.csv`, `products_raw_messy.csv`, `orders_raw_messy.csv`, `payments_raw_messy.csv`. They are **not** part of this repository.
- Permission to run `BULK INSERT` (a member of `bulkadmin` or `sysadmin`), and a SQL Server service account that can read the CSV directory.

**1. Start SQL Server and mount the data**

The Bronze procedure reads from `/var/opt/mssql/datasets/` inside the server's own filesystem, so the folder holding the CSVs has to be mounted at that path:

```bash
docker run -e "ACCEPT_EULA=Y" -e "MSSQL_SA_PASSWORD=<YourStrong!Passw0rd>" \
  -p 1433:1433 --name ecom-sql \
  -v "$(pwd)/datasets:/var/opt/mssql/datasets" \
  -d mcr.microsoft.com/mssql/server:2022-latest
```

**2. Clone the repository**

```bash
git clone https://github.com/DE-Adham-Amin/Ecommerce-Data-Warehouse.git
cd Ecommerce-Data-Warehouse
```

**3. Check the object names before your first run**

`scripts/silver/ddl_silver.sql` creates `silver.customer` and `silver.product` (singular), while `scripts/silver/silver_load.sql`, `scripts/gold/ddl_gold.sql` and `test/test_silver_layer.sql` all reference `silver.customers` and `silver.products` (plural). With the files exactly as committed, step 4 below fails with `Invalid object name 'silver.customers'`. Either create the two tables with the plural names, or use the singular names in the three other scripts, so that all four agree. This is tracked as the first item in [Current Limitations](#15-current-limitations).

## 12. How to Run the Project

Run the scripts in this order. Each one is self-contained and can be executed with `sqlcmd`:

```bash
# 1. Database and schemas (drops and recreates EcommerceDW)
sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i scripts/database_initialization.sql

# 2. Bronze tables
sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i scripts/bronze/ddl_bronze.sql

# 3. Bronze load (creates and runs bronze.load_bronze)
sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i scripts/bronze/done_bronze_layer.sql

# 4. Silver tables
sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i scripts/silver/ddl_silver.sql

# 5. Silver load and transformation (creates and runs silver.load_silver)
sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i scripts/silver/silver_load.sql

# 6. Gold star schema views
sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i scripts/gold/ddl_gold.sql

# 7. Data-quality checks (read-only)
sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i test/test_silver_layer.sql
sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i test/quality_checks_gold.sql
```

If SQL Server runs in the container and the scripts are on the host, copy them in or run `sqlcmd` from inside the container:

```bash
docker cp scripts ecom-sql:/scripts
docker exec -it ecom-sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P '<YourStrong!Passw0rd>' -C -i /scripts/database_initialization.sql
```

**What a successful run prints.** Each load procedure writes a banner, a per-table block with `Status: SUCCESS` and a duration in seconds, and a batch summary with the total execution time. Any failure in Bronze prints the error message, number, state and line, then re-raises the error with `THROW`.

**Order matters.** The Bronze load needs the CSV files present before it runs. Silver needs Bronze populated. Gold views compile against Silver tables, so they must exist first (subject to the naming point above).

## 13. Sample SQL Queries and Use Cases

**Monthly revenue and units sold**

```sql
SELECT d.year,
       d.month,
       d.month_name,
       SUM(f.sales_amount)          AS revenue,
       SUM(f.quantity)              AS units_sold,
       COUNT(DISTINCT f.order_id)   AS orders
FROM gold.fact_sales AS f
JOIN gold.dim_date AS d ON f.date_key = d.date_key
GROUP BY d.year, d.month, d.month_name
ORDER BY d.year, d.month;
```

**Top 10 products by revenue, with category**

```sql
SELECT TOP (10)
       p.category,
       p.product_name,
       SUM(f.sales_amount) AS revenue,
       SUM(f.quantity)     AS units_sold
FROM gold.fact_sales AS f
JOIN gold.dim_products AS p ON f.product_key = p.product_key
GROUP BY p.category, p.product_name
ORDER BY revenue DESC;
```

**Revenue by customer city**

```sql
SELECT c.customer_city,
       COUNT(DISTINCT f.order_id) AS orders,
       SUM(f.sales_amount)        AS revenue
FROM gold.fact_sales AS f
JOIN gold.dim_customers AS c ON f.customer_key = c.customer_key
GROUP BY c.customer_city
ORDER BY revenue DESC;
```

**Payment mix: method, status and amount**

```sql
SELECT payment_method,
       payment_status,
       COUNT(*)    AS payment_count,
       SUM(amount) AS total_amount
FROM gold.fact_payments
GROUP BY payment_method, payment_status
ORDER BY payment_method, total_amount DESC;
```

**Average order value by quarter**

```sql
SELECT d.year,
       d.quarter,
       COUNT(DISTINCT f.order_id)                          AS orders,
       SUM(f.sales_amount) / COUNT(DISTINCT f.order_id)    AS avg_order_value
FROM gold.fact_sales AS f
JOIN gold.dim_date AS d ON f.date_key = d.date_key
GROUP BY d.year, d.quarter
ORDER BY d.year, d.quarter;
```

**Order status distribution** (status lives in Silver, not in the Gold fact)

```sql
SELECT order_status,
       COUNT(*)          AS orders,
       SUM(total_amount) AS amount
FROM silver.orders
GROUP BY order_status
ORDER BY orders DESC;
```

**Customers with no orders** (a dimension-driven question the fact cannot answer alone)

```sql
SELECT c.customer_id, c.customer_name, c.customer_city
FROM gold.dim_customers AS c
LEFT JOIN gold.fact_sales AS f ON c.customer_key = f.customer_key
WHERE f.order_id IS NULL;
```

**Orders whose payments do not match the order total**

```sql
SELECT o.order_id,
       o.total_amount          AS order_amount,
       SUM(p.amount)           AS paid_amount,
       o.total_amount - SUM(p.amount) AS difference
FROM silver.orders AS o
LEFT JOIN silver.payments AS p ON o.order_id = p.order_id
GROUP BY o.order_id, o.total_amount
HAVING ABS(o.total_amount - ISNULL(SUM(p.amount), 0)) > 0.01;
```

These queries also serve as the basis for the reporting use cases the warehouse was built for: revenue trending, product and category performance, geographic demand, payment-method behaviour, and payment reconciliation.

## 14. Screenshots and Diagrams

There are no screenshots, exported diagrams or dashboard images stored in this repository. The architecture diagram in [section 4](#4-data-warehouse-architecture) is a Mermaid schematic written from the actual scripts and renders directly on GitHub; it is documentation, not a captured screenshot. Execution output from the load procedures is text in the `sqlcmd` console (status and duration lines), and no log files are saved by the scripts.

## 15. Current Limitations

These are real gaps in the repository as it stands, stated so that nothing here overstates what is implemented. Each one is explained in more detail in [docs/PROJECT_DOCUMENTATION.md](docs/PROJECT_DOCUMENTATION.md#appendix-b-known-inconsistencies).

| Area | Status |
| --- | --- |
| **Silver table names disagree between scripts** | `ddl_silver.sql` creates `silver.customer` and `silver.product`; the Silver load, the Gold views and the Silver tests all use `silver.customers` and `silver.products`. A clean run breaks at the Silver load until the names are aligned. This is the one issue that blocks the pipeline end to end. |
| Source data | The four CSVs are not in the repository, and the load paths are hard-coded to `/var/opt/mssql/datasets/`, so a clean clone cannot run without the data and that mount |
| Constraints | No primary keys, foreign keys, unique indexes or check constraints anywhere; correctness relies on load logic plus manual tests |
| Load strategy | Full refresh only: no incremental load, no watermark, no change data capture, no run-history table |
| History | No slowly changing dimensions: customers and products are overwritten in place |
| Gold materialisation | Views, not tables, so every query recomputes the `ROW_NUMBER()` keys and the joins; no indexes on any Silver column |
| Error handling | `bronze.load_bronze` re-raises with `THROW`; `silver.load_silver` prints the error and returns normally, so a failed Silver load can look like a success |
| Testing | Rule queries only: no assertions, no expected-result comparison, no test framework, no CI |
| Orchestration | None: the run order exists in this README, not in a scheduler or DAG |
| Configuration | No configuration layer: database name, schema names and file paths are literals inside the scripts |
| Stale comment | The header of `ddl_silver.sql` still describes tables from a different project (`erp_px_cat_g1v2`, `erp_loc_a101`) |
| Date dimension | Built only from order dates, so it has no row for a date without orders; payment dates are not represented |
| Payments | Not deduplicated in the load, and `fact_payments` has no surrogate key of its own |
| Reconciliation | No Bronze-to-Silver row-count check, so the effect of the cleaning rules is not measured |
| Logging | Status and timings are printed to the console only; nothing is persisted |

## 16. Future Improvements

| Priority | Improvement | Addresses |
| --- | --- | --- |
| High | Align the Silver table names across the four scripts so a clean clone runs end to end | Silver table names |
| High | Add a small sample dataset or a generator script so the pipeline is runnable without external files | Source data |
| High | Re-raise errors in `silver.load_silver` with `THROW` so failures propagate as they do in Bronze | Error handling |
| Medium | Add primary keys on natural keys, foreign keys between Silver tables, and indexes on the join columns | Constraints, Gold materialisation |
| Medium | Convert the Gold views to indexed tables loaded by a `gold.load_gold` procedure | Gold materialisation |
| Medium | Add an audit table and a row-count reconciliation report per layer and per load | Reconciliation, Logging, Load strategy |
| Medium | Build a full calendar date dimension with a generator, including day-of-week, week number and month-end flags | Date dimension |
| Medium | Introduce parameterised configuration (a config table or SQLCMD variables) for the database name and file paths | Configuration |
| Low | Add incremental loading with a watermark and a merge pattern for orders and payments | Load strategy |
| Low | Add type-2 history for customers and products | History |
| Low | Turn the test scripts into a results table with pass/fail assertions and run them in CI | Testing |
| Low | Add a SQL Agent job or an orchestration DAG that runs the layers in order | Orchestration |
| Low | Refresh the stale header comment in `ddl_silver.sql` | Stale comment |

## 17. Author

**Adham Amin**, Data Engineer

- GitHub: [github.com/DE-Adham-Amin](https://github.com/DE-Adham-Amin)
- LinkedIn: [linkedin.com/in/adham-amin-data-engineer](https://www.linkedin.com/in/adham-amin-data-engineer)
- Email: [de.adham.amin@gmail.com](mailto:de.adham.amin@gmail.com)

For a deeper technical walkthrough of every script, the transformation logic and the design decisions, see [docs/PROJECT_DOCUMENTATION.md](docs/PROJECT_DOCUMENTATION.md).

## License

Released under the MIT License. See [LICENSE](LICENSE) for the full text. Copyright (c) 2026 Adham Amin.
