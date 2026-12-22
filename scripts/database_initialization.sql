/*
    Create Database and Schemas
    =====:
    Script Purpose:
    This script creates a new database named 'EcommerceDW'.
    If the database already exists, it is dropped and recreated.
    Additionally, the script sets up three schemas:
    'bronze', 'silver', and 'gold'.

    WARNING:
    Running this script will drop the entire 'EcommerceDW' database if it exists.
    All data in the database will be permanently deleted.
    Proceed with caution and ensure you have proper backups before running this script.
*/
USE master;


GO
-- Check if the database already exists and drop it if it does
IF EXISTS (SELECT 1
           FROM   sys.databases
           WHERE  name = 'EcommerceDW')
    BEGIN
        DROP DATABASE EcommerceDW;
    END

-- Create the database
CREATE DATABASE EcommerceDW;


GO
-- Use the newly created database
USE EcommerceDW;


GO
-- Create the schemas
CREATE SCHEMA bronze;


GO
CREATE SCHEMA silver;


GO
CREATE SCHEMA gold;
