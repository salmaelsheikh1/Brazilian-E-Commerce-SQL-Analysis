/* =====================================================
   Project : Olist Brazilian E-commerce Analysis
   File    : 01_setup.sql
   Purpose : Separate raw data from working (clean) copies
   ===================================================== */


use OlistDB;
Go

-- raw = original imported data, never modified
-- clean = working copies, all cleaning happens here
create schema raw;
GO

create schema clean;
Go

-- Move the original tables to the raw schema
Alter schema raw transfer dbo.customers;
Alter schema raw transfer dbo.geolocation;
Alter schema raw transfer dbo.CategoryTranslation;
Alter schema raw transfer dbo.OrderReviews;
Alter schema raw transfer dbo.OrderItems;
Alter schema raw transfer dbo.OrderPayments;
Alter schema raw transfer dbo.Orders;
Alter schema raw transfer dbo.Products;
Alter schema raw transfer dbo.Sellers;

-- Create working copies in the clean schema
select * into clean.customers from raw.customers;
select * into clean.geolocation from raw.geolocation;
select * into clean.CategoryTranslation from raw.CategoryTranslation;
select * into clean.OrderReviews from raw.OrderReviews;
select * into clean.OrderItems from raw.OrderItems;
select * into clean.OrderPayments from raw.OrderPayments;
select * into clean.Orders from raw.Orders;
select * into clean.Products from raw.Products;
select * into clean.Sellers from raw.Sellers;




