# E-Commerce Data Warehouse: Technical Documentation

Detailed technical documentation for the [`Ecommerce-Data-Warehouse`](../README.md) project. It describes how the code actually works: every script, stored procedure, transformation rule and design decision, with file and line references so each statement can be checked against the source.

Return to the [project README](../README.md).

---

## Table of Contents

- [1. System Architecture](#1-system-architecture)
- [2. Data Warehouse Design](#2-data-warehouse-design)
- [3. Source Data Description](#3-source-data-description)
- [4. Data Ingestion Process](#4-data-ingestion-process)
- [5. ETL and ELT Implementation](#5-etl-and-elt-implementation)
- [6. Data Transformation Logic](#6-data-transformation-logic)
- [7. Database Schema and Relationships](#7-database-schema-and-relationships)
- [8. Data Modeling Decisions](#8-data-modeling-decisions)
- [9. SQL Scripts Explanation](#9-sql-scripts-explanation)
- [10. Data Quality Checks](#10-data-quality-checks)
- [11. Pipeline Execution Steps](#11-pipeline-execution-steps)
- [12. Error Handling and Troubleshooting](#12-error-handling-and-troubleshooting)
- [13. Configuration and Environment Variables](#13-configuration-and-environment-variables)
- [14. Technical Challenges and Solutions](#14-technical-challenges-and-solutions)
- [Appendix A: Object Inventory](#appendix-a-object-inventory)
- [Appendix B: Known Inconsistencies](#appendix-b-known-inconsistencies)

---

## 1. System Architecture

### 1.1 Components

The system is one SQL Server database, `EcommerceDW`, with three schemas that act as pipeline layers, plus a set of CSV files that live outside the database.

```mermaid
flowchart TB
    subgraph FS["Server filesystem"]
        CSV["/var/opt/mssql/datasets/*.csv"]
    end

    subgraph DB["EcommerceDW (SQL Server)"]
        subgraph BR["bronze schema"]
            BRP["bronze.load_bronze (procedure)"]
            BRT["4 raw tables"]
        end
        subgraph SL["silver schema"]
            SLP["silver.load_silver (procedure)"]
            SLT["4 cleaned tables"]
        end
        subgraph GD["gold schema"]
            GDV["5 views (3 dims + 2 facts)"]
        end
        subgraph TS["test scripts"]
            T1["test_silver_layer.sql"]
            T2["quality_checks_gold.sql"]
        end
    end

    CLIENT["sqlcmd / SSMS / Azure Data Studio"] --> BRP
    CLIENT --> SLP
    CLIENT --> GDV
    CLIENT --> T1
    CLIENT --> T2
    CSV -->|"BULK INSERT"| BRP
    BRP --> BRT
    BRT -->|"INSERT ... SELECT"| SLP
    SLP --> SLT
    SLT --> GDV
```

### 1.2 Runtime characteristics

| Characteristic | Value in this implementation |
| --- | --- |
| Processing model | Batch, set-based, single-node |
| Execution driver | A human (or any script) running `.sql` files in order; there is no scheduler |
| Data movement | Server-side. `BULK INSERT` reads files from the database server's own filesystem, not from the client |
| Materialisation | Bronze and Silver are physical tables; Gold is views |
| Load strategy | Full refresh: `TRUNCATE` then `INSERT` for Silver, `TRUNCATE` then `BULK INSERT` for Bronze |
| Transactions | No explicit `BEGIN TRANSACTION`; each statement commits on its own |
| Dependencies | None beyond the SQL Server engine itself |
| Deployment | Plain `.sql` files in version control; nothing to compile or package |

### 1.3 Layer responsibilities

| Layer | Responsibility | What it must not do |
| --- | --- | --- |
| Bronze | Land the source exactly as delivered, including duplicates, mixed formats and nulls | Clean, cast or filter anything |
| Silver | Produce one clean, typed row per business key, applying documented repair rules | Join entities together or pre-aggregate |
| Gold | Present a dimensional model with surrogate keys and stable column names for reporting | Mutate data (the views are read-only projections) |

## 2. Data Warehouse Design

### 2.1 Layer pattern

The project follows a Medallion (Bronze, Silver, Gold) layout inside a single database, with one schema per layer:

- **Bronze** (`bronze.customers_raw_messy`, `orders_raw_messy`, `products_raw_messy`, `payments_raw_messy`) is a landing zone. Column types are deliberately loose: every date column is `NVARCHAR(50)`, so no source value can be rejected at load time. The `_raw_messy` suffix states the contract: values are as delivered.
- **Silver** (`silver.customers`, `silver.products`, `silver.orders`, `silver.payments`) is the integration layer. Dates become `DATE`, money becomes `DECIMAL`, text is trimmed and lower-cased, duplicates are removed on the business key, and every row carries `dwh_create_date`.
- **Gold** (`gold.dim_customers`, `dim_products`, `dim_date`, `fact_sales`, `fact_payments`) is the presentation layer, shaped as a star schema with surrogate keys.

### 2.2 Why views in Gold

Gold is implemented with `CREATE OR ALTER VIEW` rather than tables. This means the dimensional model can never drift out of sync with Silver, and there is no extra load step or storage cost. The cost is paid at query time: each Gold query re-runs the `ROW_NUMBER()` window functions and the joins over the full Silver tables. For the data volumes this project targets (a teaching and portfolio dataset) that is a reasonable trade; for production volumes it would be the first thing to change (see section 14.6).

### 2.3 Star schema shape

Two fact views share two conformed dimensions and one date dimension:

```mermaid
erDiagram
    dim_customers ||--o{ fact_sales : "customer_key"
    dim_products  ||--o{ fact_sales : "product_key"
    dim_date      ||--o{ fact_sales : "date_key"
    dim_customers ||--o{ fact_payments : "customer_key"
    dim_date      ||--o{ fact_payments : "date_key"

    dim_customers {
        int customer_key PK
        int customer_id
        string customer_name
        string customer_city
        string customer_email
        date registration_date
    }
    dim_products {
        int product_key PK
        int product_id
        string product_name
        string category
        decimal price
    }
    dim_date {
        int date_key PK
        date full_date
        int day
        int month
        string month_name
        int quarter
        int year
    }
    fact_sales {
        int order_id
        int date_key FK
        int customer_key FK
        int product_key FK
        int quantity
        decimal price
        decimal sales_amount
    }
    fact_payments {
        int order_id
        int customer_key FK
        int date_key FK
        string payment_method
        string payment_status
        decimal amount
    }
```

The diagram shows logical relationships. No physical foreign keys are declared in the database; the relationships exist because the views join on those columns and because the Gold quality checks test them.

## 3. Source Data Description

### 3.1 Files

Four CSV files, comma-delimited, each with a header row. They are not stored in the repository; the load procedure expects them in `/var/opt/mssql/datasets/`.

| File | Rows | Delimiter | Header | Loaded by |
| --- | --- | --- | --- | --- |
| `customers_raw_messy.csv` | Not fixed | `,` | Yes, skipped with `FIRSTROW = 2` | `bronze.load_bronze` |
| `products_raw_messy.csv` | Not fixed | `,` | Yes | `bronze.load_bronze` |
| `orders_raw_messy.csv` | Not fixed | `,` | Yes | `bronze.load_bronze` |
| `payments_raw_messy.csv` | Not fixed | `,` | Yes | `bronze.load_bronze` |

Row counts are not recorded anywhere in the repository and are not asserted by any check, so the documentation deliberately does not state them.

### 3.2 Columns as received

The Bronze DDL (`scripts/bronze/ddl_bronze.sql`) defines exactly the columns the CSVs deliver, in order.

**`bronze.customers_raw_messy`** (lines 44 to 51)

| Column | Type | Note |
| --- | --- | --- |
| `customer_id` | `INT` | Business key |
| `customer_name` | `NVARCHAR(50)` | Mixed case, untrimmed |
| `email` | `NVARCHAR(50)` | Mixed case, untrimmed |
| `city` | `NVARCHAR(50)` | Nullable |
| `state` | `NVARCHAR(50)` | Nullable |
| `registration_date` | `NVARCHAR(50)` | Text in more than one format |

**`bronze.products_raw_messy`** (lines 82 to 87)

| Column | Type | Note |
| --- | --- | --- |
| `product_id` | `INT` | Business key |
| `product_name` | `NVARCHAR(50)` | Mixed case |
| `category` | `NVARCHAR(50)` | Nullable |
| `price` | `DECIMAL(10,2)` | Can be null |

**`bronze.orders_raw_messy`** (lines 62 to 71)

| Column | Type | Note |
| --- | --- | --- |
| `order_id` | `INT` | Business key |
| `customer_id` | `INT` | Reference to customer |
| `product_id` | `INT` | Reference to product |
| `order_date` | `NVARCHAR(50)` | Text in more than one format |
| `quantity` | `INT` | Can be negative or zero |
| `unit_price` | `DECIMAL(10,2)` | Can be null, zero or negative |
| `order_status` | `NVARCHAR(50)` | Mixed case, untrimmed |
| `total_amount` | `DECIMAL(10,2)` | Can be null, zero, or inconsistent with quantity and price |

**`bronze.payments_raw_messy`** (lines 98 to 105)

| Column | Type | Note |
| --- | --- | --- |
| `payment_id` | `INT` | Business key |
| `order_id` | `INT` | Reference to order |
| `payment_date` | `NVARCHAR(50)` | Text in more than one format |
| `payment_method` | `NVARCHAR(50)` | Mixed case |
| `payment_status` | `NVARCHAR(50)` | Mixed case |
| `amount` | `NUMERIC(10,2)` | Can be null or negative |

### 3.3 What "messy" means here

The cleaning rules in `silver.load_silver` are the authoritative statement of the defects the data contains. Read together, they say the source has: dates in several string formats, duplicate rows per business key, null and empty text, mixed case and whitespace padding, negative and zero quantities, null/zero/negative prices, and totals that disagree with quantity multiplied by price. The exact rules are in section 6.

## 4. Data Ingestion Process

### 4.1 Sequence

`scripts/bronze/done_bronze_layer.sql` creates `bronze.load_bronze` (line 43) and calls it on the last line of the file (`EXECUTE bronze.load_bronze;`), so running the script both deploys and runs the load.

Inside the procedure, for each of the four tables in this order: customers, orders, products, payments:

1. Record `@start_date = GETDATE()`.
2. `PRINT` a header naming the table.
3. `TRUNCATE TABLE bronze.<table>` (lines 83, 109, 135, 161).
4. `BULK INSERT` the matching CSV with the options below.
5. Record `@end_date`, then `PRINT '   Status: SUCCESS'` and the elapsed seconds.

After all four, it prints a batch summary with the total elapsed time.

### 4.2 Bulk insert options

Every `BULK INSERT` uses the same three options:

| Option | Value | Effect |
| --- | --- | --- |
| `FIRSTROW` | `2` | Skips the header row; data starts on line 2 |
| `FIELDTERMINATOR` | `','` | Comma-delimited input |
| `TABLOCK` | (flag) | Takes a bulk-update table lock, which reduces logging and speeds the load |

Not set, and therefore relevant limitations: no `ROWTERMINATOR`, no `FIELDQUOTE` or text qualifier, no `CODEPAGE`, no `MAXERRORS`, no `ERRORFILE`, and no `FIRE_TRIGGERS`. A quoted field containing a comma would therefore split incorrectly, and a malformed row aborts the statement with no error file written.

### 4.3 Paths and permissions

The file paths are server-side absolute paths (`/var/opt/mssql/datasets/<file>.csv`), so:

- The CSV files must be visible to the SQL Server process, which in a container means a bind mount or `docker cp` into that directory.
- The account running SQL Server must have read access to the files.
- The caller must hold `BULK INSERT` permission (member of `bulkadmin` or `sysadmin`).

### 4.4 Load semantics

`TRUNCATE` first, `BULK INSERT` second, with no transaction wrapping the pair. The load is therefore a full refresh, and a failure part-way leaves the earlier tables truncated and reloaded while the failing table keeps its previous (now truncated) state. See section 12 for the recovery steps.

## 5. ETL and ELT Implementation

### 5.1 Where each pattern applies

| Stage | Pattern | Where | Why |
| --- | --- | --- | --- |
| File to Bronze | EL (extract and load, no transform) | `bronze.load_bronze` | Preserving the raw values makes defects reproducible and auditable |
| Bronze to Silver | T (transform in the warehouse) | `silver.load_silver` | Set-based T-SQL is enough for these volumes, and keeping the rules in the database keeps them next to the data |
| Silver to Gold | T (presentation) | `scripts/gold/ddl_gold.sql` | Views express the model declaratively; no separate load |

There is no external ETL tool and no client-side code: no Python, no SSIS, no ADF. Extraction is a `BULK INSERT`; transformation is `INSERT ... SELECT`.

### 5.2 Silver load pattern

Each of the four Silver tables follows the same shape:

```text
TRUNCATE TABLE silver.<table>;

INSERT INTO silver.<table> (columns...)
SELECT <transformations...>
FROM (
    SELECT ROW_NUMBER() OVER (PARTITION BY <business key> ORDER BY <tie-breaker>) AS flag,
           *
    FROM bronze.<table>_raw_messy
) AS t
WHERE flag = 1;
```

Points that matter when reading the code:

- The window function is computed in a derived table, and `flag = 1` then keeps one row per business key. There is no `DISTINCT` and no `MERGE`.
- `dwh_create_date` is not in the column list; the `DEFAULT GETDATE()` constraint on the table fills it.
- Transformations are applied in the `SELECT` that feeds the insert, so Bronze is never modified and can be re-read.
- Only the payments load omits the deduplication step entirely (see 6.4).

### 5.3 Execution

`silver.load_silver` is created at line 79 of `scripts/silver/silver_load.sql` and executed on the last line of the same file. As with Bronze, running the script deploys and runs it.

## 6. Data Transformation Logic

This section states each rule exactly as the code implements it, with the caveats the code implies.

### 6.1 Date parsing (customers, orders, payments)

All three date columns use the same five-attempt `CASE` chain with `TRY_CONVERT(DATE, <column>, <style>)`. `TRY_CONVERT` returns `NULL` instead of raising an error when the text cannot be parsed, which is what makes the chain safe.

| Attempt | Style | Interpreted as |
| --- | --- | --- |
| 1 | `23` | `yyyy-mm-dd` |
| 2 | `110` | `mm-dd-yyyy` |
| 3 | `111` | `yyyy/mm/dd` |
| 4 | `101` | `mm/dd/yyyy` |
| 5 | `103` | `dd/mm/yyyy` |

The order is deliberate: the unambiguous ISO form is tried first. If all five fail, the `CASE` returns `NULL`, so an unparseable value becomes a null date rather than an error. The Silver tests treat a null date as a defect (rule 1.1, 3.1, 4.1), which is how those rows get surfaced.

Caveat worth knowing: styles 101 and 103 are both day/month ambiguous. For a value such as `03/04/2024`, attempt 4 succeeds as 3 April and attempt 5 is never reached, so the mm/dd reading always wins. There is no per-row format detection.

### 6.2 Customers

| Rule | Implementation | Consequence |
| --- | --- | --- |
| One row per `customer_id` | `ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY registration_date)` and `flag = 1` | `registration_date` is ordered as the raw `NVARCHAR` value, so this is a lexical ordering, not a date ordering. Because SQL Server sorts `NULL` first in ascending order, a row with a null date can be the one kept. |
| Name and email standardised | `LOWER(TRIM(customer_name))`, `LOWER(TRIM(email))` | Empty strings stay empty; the tests flag them (rule 1.3) |
| Missing location filled | `CASE WHEN city IS NULL THEN 'N/A' ...`, same for `state` | A null city becomes the literal string `'N/A'`, which is a sentinel value, not a null |
| Date typed | Five-style `TRY_CONVERT` chain | Unparseable values become `NULL` |

### 6.3 Products

| Rule | Implementation | Consequence |
| --- | --- | --- |
| One row per `product_id` | `ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY price DESC)` | The most expensive duplicate wins. A null price sorts last in `DESC`, so it only wins if every duplicate has a null price. |
| Name and category standardised | `LOWER(TRIM(...))` | Mixed case removed |
| Missing category | `CASE WHEN category IS NULL THEN 'N/A'` | Sentinel value |
| Missing price | `CASE WHEN price IS NULL THEN 0` | A zero price is indistinguishable from a genuinely free product; test 2.6 checks negatives, and the zero case is only visible in the orders rules |

### 6.4 Payments

| Rule | Implementation | Consequence |
| --- | --- | --- |
| Date typed | Five-style `TRY_CONVERT` chain | As above |
| Method and status standardised | `LOWER(TRIM(...))` | Mixed case removed |
| Missing amount | `CASE WHEN amount IS NULL THEN 0` | A null amount becomes `0`, so "unknown" and "zero paid" are the same value downstream |
| Negative amount | `ELSE ABS(amount)` | A reversal or refund becomes a positive payment |
| Deduplication | **Not implemented.** The insert selects straight from `bronze.payments_raw_messy` | Duplicate `payment_id` values survive into Silver; the only protection is test rule 4.2, which reports them |

### 6.5 Orders

Orders carry the most logic, because three columns can disagree with each other.

**Deduplication.** `ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY <parsed order_date> DESC)`, keeping `flag = 1`. The latest parsable date wins; rows whose date cannot be parsed sort as `NULL`, which is last in `DESC`, so they lose to any row with a valid date.

**Quantity.** Evaluated twice, once for the stored value and once inside the price logic:

```sql
CASE WHEN quantity < 0 THEN ABS(quantity)
     WHEN quantity = 0 THEN 1
     ELSE quantity
END
```

Negative quantities become positive, zero becomes one. The consequence is that a return is recorded as a sale of the same size, and a zero-quantity line becomes a one-unit sale. That is a documented repair, not a rejection.

**Unit price.** The expression first computes a normalised quantity (`q` below), then applies two branches:

1. If `|unit_price| = |total_amount| / q` (the price and total already agree, up to sign), store `|unit_price|`.
2. Otherwise, if `unit_price IS NULL OR unit_price <= 0`, derive the price as `|total_amount| / q`.
3. Otherwise keep `unit_price` unchanged.

The result is wrapped in `ROUND(..., 2)` and cast to `DECIMAL(18,2)`, then stored in a `DECIMAL(10,2)` column. A value that exceeds 10 digits in total would overflow at insert time.

**Total amount.**

1. If `|total_amount| = |unit_price| * q`, store `|total_amount|` (this is what flips a negative total that is arithmetically consistent with the price).
2. Otherwise, if `total_amount IS NULL OR total_amount = 0`, recompute it as `|unit_price| * q`.
3. Otherwise keep `total_amount` unchanged.

So a total that is neither consistent with the price nor missing is trusted as delivered, even if it is negative. Silver test rule 3.8 reports negative totals and rule 3.10 reports totals that disagree with `quantity * unit_price`, which is how a surviving inconsistency is caught.

**Status.** `LOWER(TRIM(order_status))`. No allowed-value list is enforced; the distinct values are whatever the source contains.

### 6.6 What the rules do not do

- No rule rejects a row. Everything is repaired or defaulted; defects survive as sentinel values (`'N/A'`, `0`, `1`) or as nulls, and are reported by the test scripts.
- No rule deduplicates payments.
- No rule validates that `customer_id` and `product_id` in orders exist in the dimensions, and no rule validates that `order_id` in payments exists in orders. Those relationships are only checked in the Gold layer.
- No rule trims or standardises `order_id`-style keys, since they are integers.

## 7. Database Schema and Relationships

### 7.1 Database and schemas

`scripts/database_initialization.sql`:

- `USE master;` then `IF EXISTS (SELECT 1 FROM sys.databases WHERE name = 'EcommerceDW') DROP DATABASE EcommerceDW;`
- `CREATE DATABASE EcommerceDW;`
- `CREATE SCHEMA bronze;` (line 38), `CREATE SCHEMA silver;` (line 42), `CREATE SCHEMA gold;` (line 46)
- `GO` separators between batches, because `CREATE SCHEMA` must be its own batch.

Dropping the database requires that no other session is connected to it, and deletes all data.

### 7.2 Silver table definitions

| Table | Columns and types | Audit column |
| --- | --- | --- |
| `silver.payments` (line 47) | `payment_id INT`, `order_id INT`, `payment_date DATE`, `payment_method NVARCHAR(50)`, `payment_status NVARCHAR(50)`, `amount DECIMAL(10,2)` | `dwh_create_date DATETIME2 DEFAULT GETDATE()` |
| `silver.customer` (line 63) | `customer_id INT`, `customer_name NVARCHAR(50)`, `email NVARCHAR(50)`, `city NVARCHAR(50)`, `state NVARCHAR(50)`, `registration_date DATE` | same |
| `silver.product` (line 80) | `product_id INT`, `product_name NVARCHAR(50)`, `category NVARCHAR(50)`, `price DECIMAL(10,2)` | same |
| `silver.orders` (line 95) | `order_id INT`, `customer_id INT`, `product_id INT`, `order_date DATE`, `quantity INT`, `unit_price DECIMAL(10,2)`, `order_status NVARCHAR(50)`, `total_amount DECIMAL(10,2)` | same |

No table has a `PRIMARY KEY`, `FOREIGN KEY`, `UNIQUE` or `CHECK` constraint. The only constraint in the schema is the `DEFAULT` on `dwh_create_date`.

Naming note: this script creates `silver.customer` and `silver.product` (singular), while every other script references `silver.customers` and `silver.products` (plural). See Appendix B.

### 7.3 Gold view definitions

| View | Source | Key generation | Columns |
| --- | --- | --- | --- |
| `gold.dim_customers` (line 36) | `silver.customers` | `ROW_NUMBER() OVER (ORDER BY customer_id)` | `customer_key`, `customer_id`, `customer_name`, `customer_city` (aliased from `city`), `customer_email` (aliased from `email`), `registration_date` |
| `gold.dim_products` (line 57) | `silver.products` | `ROW_NUMBER() OVER (ORDER BY product_id)` | `product_key`, `product_id`, `product_name`, `category`, `price` |
| `gold.dim_date` (line 77) | `silver.orders` | `ROW_NUMBER() OVER (ORDER BY order_date)` | `date_key`, `full_date`, `day`, `month`, `month_name`, `quarter`, `year` |
| `gold.fact_sales` (line 116) | `silver.orders` | none (grain is `order_id`) | `order_id`, `date_key`, `customer_key`, `product_key`, `quantity`, `price` (from `unit_price`), `sales_amount` (from `total_amount`) |
| `gold.fact_payments` (line 156) | `silver.payments` | none | `order_id`, `customer_key`, `date_key`, `payment_method`, `payment_status`, `amount` |

`dim_customers` does not project `state`, although Silver holds it.

### 7.4 Join paths

- `fact_sales` joins `dim_customers` on `customer_id`, `dim_products` on `product_id`, and `dim_date` on `order_date = full_date`. All three are `LEFT OUTER JOIN`, so an order with an unmatched customer or product still appears, with a null key.
- `fact_payments` joins `silver.orders` on `order_id` to reach `customer_id`, then `dim_customers` on `customer_id`, then `dim_date` on `o.order_date = d.full_date`. It does not use `payment_date` for the date key, so a payment is dated by its order.
- `dim_date` is built only from `silver.orders.order_date`, so a payment for an order with a null order date gets a null `date_key`.

## 8. Data Modeling Decisions

| Decision | Rationale in the code | Trade-off |
| --- | --- | --- |
| Medallion layering inside one database | Each layer is a schema, so a single connection can run the whole pipeline and the layers are easy to compare | No physical isolation or separate storage per layer |
| Loose types in Bronze | Dates as `NVARCHAR(50)` guarantee the load cannot fail on a bad value, preserving the raw evidence | Everything must be re-parsed downstream |
| Typed columns in Silver | `DATE` and `DECIMAL(10,2)` make the layer safe to query and comparable | Unparseable values become `NULL` and can only be caught by tests |
| Surrogate keys from `ROW_NUMBER()` | No sequence objects or identity columns needed; keys are deterministic for a given set of rows | Keys are recomputed on every query and shift when the underlying set changes, so they are not stable identifiers across loads |
| Natural keys retained in dimensions | Facts and reports can still trace back to source identifiers | Slight redundancy in the dimension |
| Star schema over a snowflake | Product category is kept in `dim_products` rather than a separate category dimension | Category is not reusable across other facts |
| `dim_date` derived from the fact data | No calendar table to maintain | Sparse dimension: no rows for dates with no orders, and no fiscal or week attributes |
| `LEFT JOIN` from facts to dimensions | No silent loss of fact rows during a partial load | Null keys can appear in reports; the Gold checks are needed to detect them |
| Repair, never reject | Every defect is corrected or defaulted so the pipeline always completes | Some business distinctions are lost: a refund becomes a sale, an unknown amount becomes zero |
| Full refresh | Simplest correct behaviour without a watermark or audit infrastructure | No history, no incrementality, and cost grows with source size |
| Views in Gold | The model cannot drift from Silver and needs no load step | Every query recomputes the model |
| No constraints | Loads are never blocked by referential ordering, and the checks live in test scripts | Nothing at the database level prevents bad data |

## 9. SQL Scripts Explanation

### 9.1 `scripts/database_initialization.sql` (46 lines)

Drops and recreates `EcommerceDW`, then creates the three schemas. It is the only script that operates in `master`. Its header carries an explicit warning that running it deletes the database.

### 9.2 `scripts/bronze/ddl_bronze.sql` (105 lines)

Creates the four raw tables. Each table is guarded with `IF OBJECT_ID('bronze.<table>', 'U') IS NOT NULL DROP TABLE ...` before `CREATE TABLE`, so the script is re-runnable and destructive. No indexes, keys or constraints are created.

### 9.3 `scripts/bronze/done_bronze_layer.sql` (225 lines)

Creates `bronze.load_bronze` with `CREATE OR ALTER PROCEDURE` and executes it.

- Declares four `DATETIME` variables for per-table and batch timing.
- Wraps the whole load in `BEGIN TRY ... BEGIN CATCH`.
- Per table: `TRUNCATE`, `BULK INSERT` with `FIRSTROW = 2`, `FIELDTERMINATOR = ','`, `TABLOCK`, then a duration `PRINT`.
- On success: a batch summary with total seconds.
- On failure: prints the error message, number, state and line, then `THROW` to re-raise to the caller.

### 9.4 `scripts/silver/ddl_silver.sql` (105 lines)

Creates the four cleaned tables with typed columns and the `dwh_create_date` audit column, using the same drop-if-exists guard. Its header comment lists `silver.erp_px_cat_g1v2` and `silver.erp_loc_a101` as tables 3 and 4, which is a leftover from another project: the script actually creates `silver.product` and `silver.orders`.

### 9.5 `scripts/silver/silver_load.sql` (501 lines)

Creates `silver.load_silver` (line 79) and executes it.

- Same timing and `TRY...CATCH` structure as Bronze.
- Four blocks, in order: customers, products, orders, payments.
- Customers, products and orders deduplicate with a `ROW_NUMBER()` derived table; payments do not.
- The orders block contains the price and total repair logic described in 6.5.
- The `CATCH` block prints the error details but **does not re-raise**, unlike Bronze. A failed Silver load therefore returns normally to the caller.

### 9.6 `scripts/gold/ddl_gold.sql` (174 lines)

Creates or replaces the five views. `CREATE OR ALTER VIEW` makes it re-runnable without dropping dependent objects. Order matters only in that the dimensions must compile before the facts that reference them within the same script execution; each view is a separate `GO` batch.

### 9.7 `test/test_silver_layer.sql` (259 lines)

Read-only validation of Silver: 6 checks on customers, 6 on products, 13 on orders, 7 on payments, each a `SELECT` that returns offending rows. Section 10 lists them.

### 9.8 `test/quality_checks_gold.sql` (125 lines)

Read-only validation of Gold: surrogate key uniqueness in the three dimensions, duplicate `full_date`, referential integrity for both facts, and null or invalid measures.

## 10. Data Quality Checks

### 10.1 Silver rules (`test/test_silver_layer.sql`)

| # | Rule | Query shape | What a result means |
| --- | --- | --- | --- |
| 1.1 | Required customer fields not null | `WHERE customer_id IS NULL OR customer_name IS NULL OR ...` | A null survived the load |
| 1.2 | No duplicate `customer_id` | `GROUP BY customer_id HAVING COUNT(*) > 1` | Deduplication failed |
| 1.3 | No empty or whitespace text | `WHERE TRIM(customer_name) = '' OR ...` | An empty string survived `LOWER(TRIM(...))` |
| 1.4 | Text standardisation applied | `WHERE customer_name <> LOWER(TRIM(customer_name))` | A value was not normalised |
| 1.5 | Positive customer ids | `WHERE customer_id <= 0` | Bad key |
| 1.6 | No future registration dates | `WHERE registration_date > CAST(GETDATE() AS DATE)` | Date defect |
| 2.1 to 2.6 | Same pattern for products, plus negative price check | As above | As above |
| 3.1 | Required order fields not null | As above | Includes `order_date`, `unit_price`, `total_amount` |
| 3.2 | No duplicate `order_id` | `GROUP BY ... HAVING COUNT(*) > 1` | Deduplication failed |
| 3.3, 3.4 | Positive order, customer and product ids | `WHERE order_id <= 0 OR customer_id <= 0 ...` | Bad keys |
| 3.5 | Quantity greater than zero | `WHERE quantity <= 0` | Repair rule did not apply |
| 3.6, 3.7 | No negative or zero unit prices | `WHERE unit_price < 0`, `= 0` | Price defect survived |
| 3.8, 3.9 | No negative or zero totals | `WHERE total_amount < 0`, `= 0` | Total defect survived |
| 3.10 | Total equals quantity times price | `WHERE ABS(total_amount - (quantity * unit_price)) > 0.01` | Arithmetic inconsistency, tolerance for rounding |
| 3.11 | No future order dates | `WHERE order_date > CAST(GETDATE() AS DATE)` | Date defect |
| 3.12, 3.13 | Status standardised and non-empty | `WHERE order_status <> LOWER(TRIM(order_status))`, `TRIM(...) = ''` | Text defect |
| 4.1 | Required payment fields not null | As above | A null survived |
| 4.2 | No duplicate `payment_id` | `GROUP BY payment_id HAVING COUNT(*) > 1` | **The only duplicate check that can actually fail**, since payments are not deduplicated in the load |
| 4.3, 4.4 | Positive payment and order ids | `WHERE ... <= 0` | Bad keys |
| 4.5 | No negative amounts | `WHERE amount < 0` | Repair rule did not apply |
| 4.6, 4.7 | Payment text standardised and non-empty | As above | Text defect |

### 10.2 Gold rules (`test/quality_checks_gold.sql`)

| # | Rule | View | Honest assessment |
| --- | --- | --- | --- |
| 1 | `customer_key` unique | `gold.dim_customers` | Structurally guaranteed by `ROW_NUMBER()`; the check documents intent but cannot fail |
| 2 | `product_key` unique | `gold.dim_products` | Same |
| 3 | `date_key` unique | `gold.dim_date` | Same |
| 4 | `full_date` unique | `gold.dim_date` | Guaranteed by `SELECT DISTINCT`; cannot fail |
| 5 | Fact to dimension integrity | `gold.fact_sales` | **Meaningful**: returns rows whose customer, product or date key has no dimension match, including null keys produced by the `LEFT JOIN` |
| 6 | Payment to dimension integrity | `gold.fact_payments` | **Meaningful**, same reasoning for customer and date |
| 7 | No null measures in sales | `gold.fact_sales` | **Meaningful** |
| 8 | No null payment amount | `gold.fact_payments` | **Meaningful** |
| 9 | No invalid sales values | `gold.fact_sales` | **Meaningful** |
| 10 | No negative payment amounts | `gold.fact_payments` | **Meaningful** |

### 10.3 How validation is operated

Both scripts are `SELECT`-only, use `PRINT` for section headers, and are read by a human: an empty result set means the rule passed. There is no assertion, no expected-value comparison, no test framework, no results table and no CI job. A defect is only noticed if someone runs the script and reads the output.

## 11. Pipeline Execution Steps

### 11.1 First run from scratch

| Order | Script | Preconditions | Effect |
| --- | --- | --- | --- |
| 1 | `scripts/database_initialization.sql` | No active connection to `EcommerceDW`; permission to create databases | `EcommerceDW` and the three schemas exist and are empty |
| 2 | `scripts/bronze/ddl_bronze.sql` | Database exists | Four empty Bronze tables |
| 3 | `scripts/bronze/done_bronze_layer.sql` | CSVs present at `/var/opt/mssql/datasets/`; `BULK INSERT` permission | Bronze populated; `bronze.load_bronze` deployed |
| 4 | `scripts/silver/ddl_silver.sql` | Database exists | Four empty Silver tables |
| 5 | `scripts/silver/silver_load.sql` | Bronze populated; **table names aligned (see Appendix B)** | Silver populated; `silver.load_silver` deployed |
| 6 | `scripts/gold/ddl_gold.sql` | Silver populated | Five Gold views created |
| 7 | `test/test_silver_layer.sql` | Silver populated | Rule results printed |
| 8 | `test/quality_checks_gold.sql` | Gold views exist | Rule results printed |

### 11.2 Subsequent runs

Steps 2 and 4 are only needed if the table definitions changed. A routine refresh is: step 3 (Bronze reload), step 5 (Silver reload), then the tests. Step 6 is needed again only if the view definitions changed.

### 11.3 Verification points

| After | What to confirm |
| --- | --- |
| Step 3 | The console shows `Status: SUCCESS` and a duration for all four tables, then a batch summary |
| Step 5 | Same, for the four Silver tables |
| Step 6 | `SELECT * FROM sys.views WHERE schema_id = SCHEMA_ID('gold')` returns five rows |
| Step 7 and 8 | Every result set is empty, or the returned rows are understood and accepted |

## 12. Error Handling and Troubleshooting

### 12.1 Implemented error handling

| Mechanism | Where | Behaviour |
| --- | --- | --- |
| `BEGIN TRY ... BEGIN CATCH` | Both load procedures | Wraps the whole batch |
| Error detail `PRINT` | Both `CATCH` blocks | Prints message, number, state and line |
| `THROW` | `bronze.load_bronze` only | Re-raises the original error to the caller |
| No `THROW` | `silver.load_silver` | Prints the error and returns normally |
| No transaction | Both procedures | A failure leaves earlier tables loaded and the failing table truncated |
| No logging table | Whole project | Nothing is persisted; the console is the only record |
| No retry or error file | `BULK INSERT` options | A bad row aborts the statement; no `ERRORFILE` is written |

### 12.2 Common failures and what to check

| Symptom | Likely cause | Check and fix |
| --- | --- | --- |
| `Invalid object name 'silver.customers'` at step 5 | `ddl_silver.sql` created `silver.customer` (singular) | Align the names across the four scripts (Appendix B) |
| `Cannot bulk load because the file ... could not be opened` | CSVs not at `/var/opt/mssql/datasets/`, or the SQL Server service account cannot read them | Confirm the mount or `docker cp`, then check file permissions and ownership |
| `Cannot bulk load. The file ... does not exist` | Same as above, wrong filename | Filenames are hard-coded: `customers_raw_messy.csv`, `orders_raw_messy.csv`, `products_raw_messy.csv`, `payments_raw_messy.csv` |
| `You do not have permission to use the bulk load statement` | Caller is not in `bulkadmin` or `sysadmin` | Grant `BULK INSERT` on the target tables or add the role |
| `Cannot drop database "EcommerceDW" because it is currently in use` | Another session connected | Close other sessions, or set the database to single user first |
| `String or binary data would be truncated` | A CSV value longer than `NVARCHAR(50)`, or a number wider than `DECIMAL(10,2)` | Widen the Bronze column, or investigate the source row |
| Truncate succeeds but insert fails | Type or overflow problem in the transform | Re-run the Bronze load to repopulate, then fix the rule |
| Silver load "succeeds" but tables are empty | The `CATCH` does not re-raise, so a failure looks like success | Read the printed `SILVER LOADING FAILED` block; consider adding `THROW` |
| Gold views return nothing | Silver tables empty, or the views were created before the tables | Re-run steps 5 and 6 in order |
| Fact rows with null keys | Source references that do not exist in the dimensions | Run Gold check 5 or 6 to list them |

### 12.3 Recovery pattern

Because there are no transactions, the safe recovery is to re-run the affected layer from its load step, which is idempotent: `TRUNCATE` removes whatever partial state exists and the insert rebuilds it. If the table definition itself is in doubt, re-run the DDL script first, which drops and recreates the table.

## 13. Configuration and Environment Variables

### 13.1 There is no configuration layer

The project has no `.env` file, no `config` table, no SQLCMD variables, no parameters on the procedures and no environment-specific settings. Every setting is a literal in the scripts:

| Setting | Value | Where |
| --- | --- | --- |
| Database name | `EcommerceDW` | `database_initialization.sql`; `USE EcommerceDW` at the top of every other script |
| Schema names | `bronze`, `silver`, `gold` | `database_initialization.sql`, and as object prefixes throughout |
| Source directory | `/var/opt/mssql/datasets/` | `done_bronze_layer.sql` lines 86, 112, 138, 164 |
| Source filenames | `customers_raw_messy.csv`, `orders_raw_messy.csv`, `products_raw_messy.csv`, `payments_raw_messy.csv` | Same lines |
| Header row | `FIRSTROW = 2` | Four `BULK INSERT` statements |
| Delimiter | `','` | Four `BULK INSERT` statements |
| Date styles | `23, 110, 111, 101, 103` in that order | `silver_load.sql`, three blocks |
| Sentinel values | `'N/A'` for missing text, `0` for missing price or amount, `1` for zero quantity | `silver_load.sql` |
| Rounding | 2 decimal places | `silver_load.sql`, orders block |

### 13.2 Changing a setting

| To change | Edit | Risk |
| --- | --- | --- |
| Database name | `database_initialization.sql` and the `USE` line in all other scripts | Easy to miss one script; nothing validates the name |
| Data location | The four `FROM` paths in `done_bronze_layer.sql` | Paths are per statement, not per procedure parameter |
| Delimiter or header offset | The four `WITH (...)` blocks | No text qualifier support, so switching to quoted CSV needs more than a delimiter change |
| Date formats | The `TRY_CONVERT` chains in `silver_load.sql` | Three copies of the same chain; a fourth format has to be added in all three |

### 13.3 Connection settings

Server, authentication and password are not part of the repository: they are supplied by whatever client runs the scripts (`sqlcmd -S`, `-U`, `-P`). Credentials are never stored in the scripts.

## 14. Technical Challenges and Solutions

### 14.1 Dates arriving as text in several formats

**Problem.** Three date columns are delivered as strings and at least five formats appear across the data. A single `CAST` would fail the whole batch on the first non-matching row.

**Solution.** A `CASE` chain of `TRY_CONVERT(DATE, col, style)` attempts the ISO format first and falls back through four others; the first success wins and an unparseable value becomes `NULL` instead of an error.

**Cost.** Ambiguous values are resolved by attempt order rather than by detection, and the chain is duplicated across three blocks, so a new format must be added in three places.

### 14.2 Duplicates without a defined key

**Problem.** The source has repeated rows for the same business key, with no column that says which copy is authoritative.

**Solution.** `ROW_NUMBER() OVER (PARTITION BY <key> ORDER BY <tie-breaker>)` with `flag = 1`. The tie-breaker encodes the choice: latest parsed order date for orders, highest price for products, `registration_date` for customers.

**Cost.** Two of the three tie-breakers order on raw text columns, so the winner follows lexical (and `NULL`-first) ordering rather than business logic. This is a defensible choice for a full refresh but worth stating explicitly in an interview.

### 14.3 Quantity, price and total that disagree

**Problem.** `quantity`, `unit_price` and `total_amount` can each be negative, zero, null, or simply inconsistent with one another.

**Solution.** Normalise the quantity first (`ABS`, zero to one), then treat `|unit_price| * q` as the reference. Whichever of price and total agrees with that reference is trusted and signed positive; a missing or non-positive price is derived from the total; a missing or zero total is recomputed from the price.

**Cost.** The expression is long and nested (the unit price `CAST` alone spans 55 lines), and it trusts any total that neither agrees nor is missing. Test 3.10 is the safety net.

### 14.4 Re-runnability

**Problem.** Without idempotency, a second run either duplicates data or fails on existing objects.

**Solution.** `IF OBJECT_ID(...) DROP TABLE` before every `CREATE TABLE`, `CREATE OR ALTER` for procedures and views, and `TRUNCATE` before every insert. Any script can be run again at any time.

**Cost.** Idempotency here means destruction: a re-run of the DDL discards the layer's data, and there is no guard that asks for confirmation.

### 14.5 Reading files that the database server owns

**Problem.** `BULK INSERT` reads from the server's filesystem, not the client's, and the paths are absolute.

**Solution.** The documented setup mounts the CSV directory at `/var/opt/mssql/datasets/` in the SQL Server container, which is exactly where the procedure looks.

**Cost.** The project is not runnable from a clean clone: the data must be obtained separately and mounted at that exact path, and the SQL Server service account must be able to read it.

### 14.6 A dimensional model that stays consistent without a load step

**Problem.** Loading Gold as tables would need another procedure, another failure mode and another thing to keep in sync with Silver.

**Solution.** Gold is five views over Silver, created with `CREATE OR ALTER VIEW`.

**Cost.** `ROW_NUMBER()` over the whole dimension set runs on every query, and no index exists on any Silver column, so Gold queries do a full scan plus a sort. Converting Gold to indexed tables loaded by a `gold.load_gold` procedure is the natural next step.

### 14.7 Object names that drifted between scripts

**Problem.** `ddl_silver.sql` names two tables in the singular; the load, the Gold views and the Silver tests all use the plural. The scripts were committed separately (Bronze DDL, Bronze load, Silver DDL, Silver load, Silver tests, Gold DDL, Gold tests), and the two naming conventions were never reconciled.

**Solution in the repository.** None yet: the scripts are as committed. The README documents the mismatch and the one-line fix so a reader can run the project, and the fix is the first item in Future Improvements.

**Why it is documented rather than patched here.** The documentation was written to describe the code as it is. Changing a table name would be a code change, which is outside the scope of a documentation task and would silently alter a script the author may be about to fix himself.

## Appendix A: Object Inventory

| Object | Type | Script | Line |
| --- | --- | --- | --- |
| `EcommerceDW` | Database | `scripts/database_initialization.sql` | 28 |
| `bronze` / `silver` / `gold` | Schemas | `scripts/database_initialization.sql` | 38 / 42 / 46 |
| `bronze.customers_raw_messy` | Table | `scripts/bronze/ddl_bronze.sql` | 44 |
| `bronze.orders_raw_messy` | Table | `scripts/bronze/ddl_bronze.sql` | 62 |
| `bronze.products_raw_messy` | Table | `scripts/bronze/ddl_bronze.sql` | 82 |
| `bronze.payments_raw_messy` | Table | `scripts/bronze/ddl_bronze.sql` | 98 |
| `bronze.load_bronze` | Procedure | `scripts/bronze/done_bronze_layer.sql` | 43 |
| `silver.payments` | Table | `scripts/silver/ddl_silver.sql` | 47 |
| `silver.customer` | Table | `scripts/silver/ddl_silver.sql` | 63 |
| `silver.product` | Table | `scripts/silver/ddl_silver.sql` | 80 |
| `silver.orders` | Table | `scripts/silver/ddl_silver.sql` | 95 |
| `silver.load_silver` | Procedure | `scripts/silver/silver_load.sql` | 79 |
| `gold.dim_customers` | View | `scripts/gold/ddl_gold.sql` | 36 |
| `gold.dim_products` | View | `scripts/gold/ddl_gold.sql` | 57 |
| `gold.dim_date` | View | `scripts/gold/ddl_gold.sql` | 77 |
| `gold.fact_sales` | View | `scripts/gold/ddl_gold.sql` | 116 |
| `gold.fact_payments` | View | `scripts/gold/ddl_gold.sql` | 156 |

## Appendix B: Known Inconsistencies

| # | Inconsistency | Evidence | Effect |
| --- | --- | --- | --- |
| 1 | Singular versus plural Silver table names | `ddl_silver.sql` lines 61 to 80 create `silver.customer` and `silver.product`; `silver_load.sql` lines 123 to 199, `ddl_gold.sql` lines 44 and 64, and `test_silver_layer.sql` reference `silver.customers` and `silver.products` | The pipeline fails at the Silver load on a clean run until the names are aligned |
| 2 | Stale header comment in `ddl_silver.sql` | Lines 18 and 21 describe `silver.erp_px_cat_g1v2` and `silver.erp_loc_a101` | Misleading for a reader; no runtime effect |
| 3 | `silver.load_silver` does not re-raise | Its `CATCH` block prints and returns, while `bronze.load_bronze` calls `THROW` | A failed Silver load can be reported as a completed run |
| 4 | Payments are not deduplicated | The payments insert has no `ROW_NUMBER()` filter | Duplicate `payment_id` values reach Silver; only test 4.2 reports them |
| 5 | `dim_customers` drops `state` | `ddl_gold.sql` selects `city` and `email` but not `state` | The attribute is unavailable in the Gold layer even though Silver holds it |
| 6 | `fact_sales` drops `order_status` | The view selects quantity, price and total only | Status analysis has to query `silver.orders` directly |
| 7 | `dim_date` is built from order dates only | `ddl_gold.sql` lines 77 to 90 | Payment dates have no dimension row, and `fact_payments.date_key` comes from the order date |
| 8 | No dataset in the repository | The repository holds SQL and a licence only | The project cannot be run end to end without external data |
