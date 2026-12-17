/* =====================================================
   Project : Olist Brazilian E-commerce Analysis
   File    : 02_profiling.sql
   Purpose : Inspect each table before cleaning
   ===================================================== */

USE OlistDB;
GO

-- ===== Table: clean.Orders =====
-- Step 1: check column names and data types
exec sp_help 'clean.orders'


-- Step 2: count NULLs in each column
select count(*) as totalrows,
count(case when order_id is null then 1 end) nullorderid,
count(case when customer_id is null then 1 end) nullcustomerid,
count(case when order_status is null then 1 end) nullordersatus,
count(case when order_purchase_timestamp is null then 1 end) nullpurchased,
count(case when order_approved_at is null then 1 end) nullapprovedat,
count(case when order_delivered_carrier_date is null then 1 end) nulldeliverdcarrier,
count(case when order_delivered_customer_date is null then 1 end) nulldeliveredcustomer,
count(case when order_estimated_delivery_date is null then 1 end) nullestimateddelivery
from clean.Orders 

-- Step 3: are the NULL delivery dates explained by order status?
select order_status,
count(case when order_approved_at is null then 1 end ) nullapprovedat,
count(case when order_delivered_carrier_date is null then 1 end ) nulldeliverdcarrier,
count(case when order_delivered_customer_date is null then 1 end ) nulldeliveredcustomer
from clean.Orders
group by order_status
-- FINDING: 8 orders have status 'delivered' but no customer delivery date.
-- 14 delivered orders have no approval date, 2 have no carrier date.
-- Other NULLs are explained by order status (canceled, shipped, etc.).
-- Decision (in cleaning phase): keep rows, exclude the 8 from delivery-time calculations.

-- Step 4: is order_id unique?
select order_id, count(order_id) cnt
from clean.Orders
group by order_id
having count(order_id)>1

-- Step 5: what values exist in order_status?
select distinct order_status
from clean.Orders

-- Step 6: check that dates follow a logical order
select 
count(case when order_purchase_timestamp > order_approved_at then 1 end) approvedbeforepurchse,
count(case when order_approved_at > order_delivered_carrier_date then 1 end) deliveredcarrierbeforeapprove,
count(case when order_delivered_carrier_date > order_delivered_customer_date then 1 end) customerbeforecarreir,
count(case when order_delivered_customer_date > order_estimated_delivery_date then 1 end) customerafterestimated
from clean.Orders
-- FINDING: 1359 orders were handed to carrier before approval date.
-- FINDING: 23 orders reached the customer before the carrier date (illogical).
-- FINDING: 473 orders handed to carrier after the estimated delivery date (real delay, not an error).
-- Decision (cleaning phase): keep all rows, exclude the 23 from delivery-time calculations.

-- Step 7: check for leading/trailing spaces in text columns
select count(*) badrows
from clean.Orders
where order_id <> RTRIM(LTRIM(order_id))
or customer_id <> LTRIM(RTRIM(customer_id))
or order_status <> LTRIM(RTRIM(order_status))
-- FINDING: No leading/trailing spaces in order_id, customer_id, order_status (0 bad rows).



-- ===== Table: clean.Customers =====
-- Step 1: check column names and data types
exec sp_help 'clean.customers'

-- Step 2: zip codes: how many have fewer than 5 digits (lost leading zeros)?
select count(*) totalrows,
count (case WHEN LEN(customer_zip_code_prefix)<5 then 1 end) totallost ,
MIN(customer_zip_code_prefix) AS min_zip,
MAX(customer_zip_code_prefix) AS max_zip
from clean.customers;
-- FINDING: customer_zip_code_prefix stored as int. 23,995 of 99,441 rows (~24%)
-- lost their leading zero (min = 1003, max = 99990, no out-of-range values).
-- Decision (cleaning phase): convert to a 5-character string with leading zeros restored,
-- in both Customers and Geolocation so the two stay joinable.

-- Step 3: count NULLs in each column
select count(*) totalrows,
count(case when customer_id is null then 1 end) nullid,
count(case when customer_state is null then 1 end) nullstate,
count(case when customer_city is null then 1 end) nullcity,
count(case when customer_unique_id is null then 1 end) nulluniqueid,
count(case when customer_zip_code_prefix is null then 1 end) nullzip
from clean.customers
-- FINDING: No NULLs in any column of Customers (0 across all 5 columns).

-- Step 4: uniqueness of IDs
select count(*) totalrows,
count(distinct customer_id) distinctid,
count (distinct customer_unique_id) distincuniquetid
from clean.customers
-- FINDING: customer_id is unique (99,441 distinct = total rows) -> safe primary key.
-- FINDING: 96,096 distinct customer_unique_id -> ~3,345 orders came from repeat buyers.

-- Step 5: leading/trailing spaces in text columns
select count(*) totalrows,
count(case when RTRIM(LTRIM(customer_id))<> customer_id then 1 end) bad_customer_id,
count(case when RTRIM(LTRIM(customer_state))<> customer_state then 1 end) bad_customer_state,
count(case when RTRIM(LTRIM(customer_unique_id))<> customer_unique_id then 1 end) bad_customer_uniqueid,
count(case when RTRIM(LTRIM(customer_city))<> customer_city then 1 end) bad_customer_city
from clean.customers

-- Step 6: customer_state values
select distinct customer_state
from clean.customers
-- FINDING: customer_state has 27 distinct values, all 2-letter uppercase codes (26 states + DF). No cleaning needed.

-- Step 7: city values overview
SELECT
    COUNT(DISTINCT customer_city) AS distinct_cities,
    COUNT(CASE WHEN customer_city <> LOWER(customer_city) COLLATE Latin1_General_CS_AS THEN 1 END) AS not_lowercase,
    COUNT(CASE WHEN customer_city LIKE '%  %' THEN 1 END) AS double_spaces,
    COUNT(CASE WHEN customer_city LIKE '%[^a-z ]%' COLLATE Latin1_General_CS_AS THEN 1 END) AS has_special_chars
FROM clean.Customers;

-- Step 8: which cities contain special characters?
select distinct customer_city
from clean.customers
where customer_city like '%[^a-z ]%'

-- Step 9: Orphan check: orders whose customer_id is missing from Customers
select count(*) orphan_orders
from clean.Orders o
left join clean.Customers c ON o.customer_id = c.customer_id
where c.customer_id is null;
-- FINDING: Orphan check Orders -> Customers: 0 orders without a matching customer.
-- Safe to add FK Orders.customer_id -> Customers.customer_id later.



-- ===== Table: clean.OrderItems =====
-- Step 1: column data types
exec sp_help 'clean.orderitems'
-- FINDING: price and freight_value are stored as float (approximate type).
-- Decision (cleaning phase): convert to decimal(10,2) after verifying no value has more than 2 decimals.

-- Step 2: count NULLs in each column
select count(*) totalrows,
count(case when order_id is null then 1 end) nullid,
count(case when order_item_id is null then 1 end) nullitemid,
count(case when product_id is null then 1 end) nullproductid,
count(case when seller_id is null then 1 end) nullsellerid,
count(case when shipping_limit_date is null then 1 end) nulllimit,
count(case when price is null then 1 end) nullprice,
count(case when freight_value is null then 1 end) nullvalue
from clean.OrderItems
-- FINDING: No NULLs in any column of OrderItems (0 across all 7 columns, 112,650 rows).

-- Step 3: is (order_id, order_item_id) unique?
select count(*)
, count(order_id) totalid , count(order_item_id) totalitemid
from clean.OrderItems
group by order_id , order_item_id
having count(order_id) >1 or count(order_item_id)>1
-- FINDING: (order_id, order_item_id) is unique (0 duplicate groups) -> valid composite primary key.

-- Step 4: leading/trailing spaces in text columns
select
count(case when order_id <> RTRIM(LTRIM(order_id)) then 1 end) bad_orderid,
count(case when product_id <> RTRIM(LTRIM(product_id)) then 1 end) bad_productid,
count(case when seller_id <> RTRIM(LTRIM(seller_id)) then 1 end) bad_sellerid
from clean.OrderItems

-- Step 5: numeric checks on price and freight_value
select 
count(case when price<0 then 1 end ) negativeprice,
count(case when price=0 then 1 end ) zeroprice,
count(case when freight_value<0 then 1 end ) negativefreight,
count(case when freight_value=0 then 1 end ) zerofreight,
MIN(price) minprice, MAX(price) maxprice ,MIN(freight_value) minfreight , max(freight_value) maxfreight
from clean.OrderItems

-- Look at the most expensive items and highest freight
select top 5 *
from clean.OrderItems
order by price desc

select top 5 *
from clean.OrderItems
order by freight_value desc

-- order_item_id range
SELECT MIN(order_item_id) AS min_item_id,
       MAX(order_item_id) AS max_item_id,
       COUNT(CASE WHEN order_item_id = 0 THEN 1 END) AS zero_item_id
FROM clean.OrderItems;

-- more than 2 decimals
SELECT
    COUNT(CASE WHEN price <> ROUND(price, 2) THEN 1 END) AS price_more_than_2_dec,
    COUNT(CASE WHEN freight_value <> ROUND(freight_value, 2) THEN 1 END) AS freight_more_than_2_dec
FROM clean.OrderItems;
-- FINDING: order_item_id range 1-21, no zeros.
-- NOTE: naive float vs ROUND comparison flags ~68%/96% of rows due to float approximation, not real extra decimals.
-- Re-checked with a 0.001 tolerance (see result below).

-- Does rounding to 2 decimals change the value meaningfully?
SELECT
    COUNT(CASE WHEN ABS(price - ROUND(price, 2)) > 0.001 THEN 1 END) AS price_real_extra_decimals,
    COUNT(CASE WHEN ABS(freight_value - ROUND(freight_value, 2)) > 0.001 THEN 1 END) AS freight_real_extra_decimals
FROM clean.OrderItems;
-- FINDING: price and freight_value have at most 2 real decimal places (checked with 0.001 tolerance).
-- Safe to convert float -> decimal(10,2) in the cleaning phase.

-- Step 6: Orphan check: orderitems whose orderid is missing from orders
select count(*) orphanorders
from clean.OrderItems i
left join clean.Orders o
on i.order_id = o.order_id
where o.order_id is null 
-- FINDING: Orphan check OrderItems -> Orders: 0 items without a matching order.
-- Safe to add FK OrderItems.order_id -> Orders.order_id later.

-- Step 7: Orphan check: orderitems whose productid is missing from products
select count(*) as orphanproducts 
from clean.OrderItems i
left join clean.Products p
on p.product_id = i.product_id
where p.product_id is null ;
-- FINDING: 0 order items with a product_id missing from Products.

-- Step 8: Orphan check: orderitems whose sellerid is missing from sellers
select count(*) orphansellers
from clean.OrderItems i
left join clean.Sellers s
on i.seller_id = s.seller_id
where s.seller_id is null 
-- FINDING: 0 order items with a seller_id missing from Sellers. 



-- ===== Table: clean.OrderPayments =====
-- Step 1: check column names and data types
exec sp_help 'clean.orderpayments';
-- FINDING: payment_value is stored as float (approximate type).
-- Decision (cleaning phase): convert to decimal(10,2) after verifying no real extra decimals.

-- Step 2: count NULLs in each column
select
count(case when order_id is null then 1 end) nullid,
count(case when payment_installments is null then 1 end) nullinstallment,
count(case when payment_sequential is null then 1 end) nullseq,
count(case when payment_type is null then 1 end) nulltype,
count(case when payment_value is null then 1 end) nullvalue
from clean.OrderPayments
-- FINDING: No NULLs in any column of OrderPayments (0 across all 5 columns, 103,886 rows).

-- Step 3: is (order_id, payment_sequential) unique?
select count(*) cnt
from clean.OrderPayments
group by order_id , payment_sequential
having count(*)>1;

-- Step 4: leading/trailing spaces in text columns
select 
count(case when order_id <> RTRIM(LTRIM(order_id)) then 1 end) badid,
count(case when payment_type <> RTRIM(LTRIM(payment_type)) then 1 end) badtype
from clean.OrderPayments;
-- FINDING: No leading/trailing spaces in order_id or payment_type of OrderPayments (0 bad rows each).

-- Step 5: numeric checks
select
count(case when payment_sequential = 0 then 1 end) zeroseq,
count(case when payment_sequential < 0 then 1 end) negativeseq,
count(case when payment_installments = 0 then 1 end) zeroinstallment,
count(case when payment_installments < 0 then 1 end) negativeinstallment,
count(case when payment_value = 0 then 1 end) zerovalue,
count(case when payment_value < 0 then 1 end) negativevalueinstallment,
min(payment_sequential)min_seq,
max(payment_sequential) max_seq,
min(payment_installments) min_installments,
max(payment_installments) max_installments,
min(payment_value) min_value,
max(payment_value) max_value
from clean.OrderPayments

-- Step 5b: zero installments and zero payment values
select *
from clean.OrderPayments
where payment_installments = 0 or payment_value =0
-- FINDING: 9 payments have payment_value = 6 are vouchers, 3 are 'not_defined'.
-- FINDING: 2 credit_card payments have payment_installments = 0 (illogical) but real values (58.69, 129.94).
-- Decision (cleaning phase): set the 2 zero installments to NULL; keep zero-value rows, exclude from average-payment calcs.

-- Step 5c: highest payments
select top 5 *
from clean.OrderPayments
order by payment_value desc
-- FINDING: Top payments (6726-13664) are credit_card/boleto and match price + freight of the same orders in OrderItems.
-- Kept as genuine high-value orders

-- Step 6: payment_type values
select payment_type , count(*) cnt
from clean.OrderPayments
group by payment_type
-- FINDING: 5 distinct payment_type values, consistently spelled (credit_card, boleto, voucher, debit_card, not_defined).

-- Step 6b: zero-value rows among not_defined
select 
count(case when payment_value=0 then 1 end) zerovalue
from clean.OrderPayments
where payment_type = 'not_defined'

-- Step 6c: orders of the 'not_defined' payments
select *
from clean.OrderPayments
where order_id in (
select order_id from clean.OrderPayments where payment_type= 'not_defined'
)
order by order_id desc
-- FINDING: each of the 3 orders has only one payment row (the not_defined, value 0).
-- Decision (cleaning phase): keep the rows (deleting would leave orders with no payment record);
-- exclude them from payment-type and payment-value analysis.

-- Step 6d: status of the orders with only a 'not_defined' payment
SELECT order_id, order_status
FROM clean.Orders
WHERE order_id IN (
    'c8c528189310eaa44a745b8d9d26908b',
    '4637ca194b6387e2d538dc89b124b0ee',
    '00b1cb0320190ca0daa2c88b35206009'
);
-- FINDING: all 3 orders have order_status = 'canceled' -> the empty 'not_defined' payment is explained.
-- Decision (cleaning phase): keep the rows; exclude canceled orders from revenue and payment-type analysis

-- Step 7: orphan check OrderPayments -> Orders
select count(*) orphan_payments
from clean.OrderPayments p
left join 
clean.Orders o
on p.order_id = o.order_id
where o.order_id is null
-- FINDING: 0 payments with an order_id missing from Orders. Safe to add FK later.

-- Step 8: does payment_value have real extra decimals? (0.001 tolerance)
select
count(case when ABS(payment_value - ROUND (payment_value ,2)) > 0.001 then 1 end)  payment_real_extra_decimals
from clean.OrderPayments
-- FINDING: payment_value has at most 2 real decimal places. Safe to convert float -> decimal(10,2) in the cleaning phase.



-- ===== Table: clean.OrderReviews =====
-- Step 1: check column names and data types
exec sp_help 'clean.orderreviews'

-- Step 1b: longest comment
select max(len(review_comment_message))
from clean.OrderReviews
-- FINDING: longest comment is 208 characters (limit is 500) -> no truncation risk.

-- Step 2: count NULLs in each column
select
count(case when review_id is null then 1 end) nullid,
count(case when order_id is null then 1 end) nullorderid,
count(case when review_comment_title is null then 1 end) nulltitle,
count(case when review_score is null then 1 end) nullscore,
count(case when review_comment_message is null then 1 end) nullmessege,
count(case when review_creation_date is null then 1 end) nulldate,
count(case when review_answer_timestamp is null then 1 end) nulltimestamp
from clean.OrderReviews
-- FINDING: No NULLs in review_id, order_id, review_score, review_creation_date, review_answer_timestamp.
-- FINDING: review_comment_title NULL in 87,658 rows (~88%); review_comment_message NULL in 58,256 rows (~59%).
-- Both are expected: most customers leave a score without a written comment.

-- Step 3a: is review_id unique?
select count(*) cnt 
from (
select
review_id , count(*) cnt
from clean.OrderReviews
group by review_id
having count(*) >1) t;

-- Step 3b: how many reviews per order?
select count(*) cnt from(
select order_id , count(*) total
from clean.OrderReviews
group by order_id
having count(*) >1) t;

-- Step 3c: look at duplicated review_ids
select top 20* 
from clean.orderreviews
where review_id in 
(
select review_id
from clean.OrderReviews
group by review_id
having COUNT(*) >1
) ORDER BY review_id

-- Step 3d: groups identical in every column (including order_id)
select count(*) identicalgroups from (
select * , count(*) cnt
from clean.OrderReviews
group by review_id , order_id , review_score , review_answer_timestamp , review_comment_message , review_comment_title
, review_creation_date
having count(*)>1 ) t;
-- FINDING: 0 fully identical groups -> no exact duplicate rows; nothing to delete as duplicates.

-- Step 3e: is (review_id, order_id) unique?
select count(*) cnt
from clean.OrderReviews
group by review_id , order_id
having count(*)>1
-- FINDING: (review_id, order_id) is unique (0 duplicate pairs) -> valid composite primary key.
-- NOTE: review_id alone is NOT unique (789 values appear more than once, linked to different orders).

-- Step 3f: do the orders sharing a review belong to the same customer?
select r.review_id , count(r.order_id) totalorders , count(distinct c.customer_unique_id) customercount
from clean.OrderReviews r
join clean.Orders o
on r.order_id = o.order_id
join clean.customers c
on c.customer_id = o.customer_id
group by r.review_id 
having count(r.order_id)>1
-- FINDING: every duplicated review_id is linked to 2 (sometimes 3) orders, all from the SAME customer_unique_id
-- (customercount = 1 in all rows). Confirms: one customer, multiple orders, one shared review.
-- Decision (cleaning phase): keep all rows; use COUNT(DISTINCT review_id) when counting reviews.

-- Step 3g: look at orders that have more than one review
select order_id , count(*)
from clean.OrderReviews
group by order_id
having count(*)>1

-- Step 4: leading/trailing spaces in text columns
select count(*) totalrows,
count(case when datalength(review_id) <> datalength(ltrim(rtrim(review_id))) then 1 end) badreviewid,
count(case when datalength(order_id) <> datalength(ltrim(rtrim(order_id))) then 1 end) badorderid,
count(case when datalength(review_comment_message) <> datalength(ltrim(rtrim(review_comment_message))) then 1 end) badmessage,
count(case when datalength(review_comment_title) <> datalength(ltrim(rtrim(review_comment_title))) then 1 end) badtitle 
from clean.OrderReviews
-- FINDING: review_id and order_id are clean (0 bad rows each).
-- review_comment_message has 8,064 rows and review_comment_title has 1,974 rows with extra spaces.
-- NOTE: the first attempt with the <> comparison found only 75 and 2 rows, because <> ignores
-- trailing spaces. The DATALENGTH version is the reliable one.

-- Step 4b: look at examples of the bad rows (brackets show where the spaces are)
select top 10 
'[' + review_comment_message +']' reviewmessage,
DATALENGTH(review_comment_message) lenbefore,
DATALENGTH(RTRIM(LTRIM(review_comment_message))) lenafter
from clean.OrderReviews
where DATALENGTH(review_comment_message)<> DATALENGTH(RTRIM(LTRIM(review_comment_message)))
-- FINDING: in the 10 sampled messages, each has exactly one extra space at the END of the text
-- (length drops by 2 bytes = 1 character, since the column is nvarchar).
-- Decision (cleaning phase): apply LTRIM(RTRIM()) to review_comment_message and review_comment_title.
-- Spaces at the edges carry no meaning, so removing them does not change the content, but it
-- prevents the same text being treated as different values. NULLs stay NULL; IDs are untouched.

-- Step 5: review_score values
select distinct review_score
from clean.OrderReviews
-- FINDING: review_score has 5 distinct values (1 to 5), all within the expected range.
-- No NULLs (confirmed in Step 2), no zero or out-of-range values.
-- Decision (cleaning phase): no cleaning needed for review_score.

-- Step 6: date logic (the survey is sent first, then the customer answers)
select count(*) totalrows,
count(case when review_creation_date > review_answer_timestamp then 1 end) answerbeforecreation,
count(case when review_creation_date < review_answer_timestamp then 1 end) answeraftercreation,
count(case when review_creation_date = review_answer_timestamp then 1 end) answersamedaayascreation,
min(review_creation_date) min_creation,
max(review_creation_date) max_creation,
min(review_answer_timestamp) min_answer,
max(review_answer_timestamp) max_answer
from clean.OrderReviews;
-- FINDING: no logical date errors. All 99,224 answers come after the creation date (0 before, 0 equal).
-- NOTE: review_creation_date has no time part (always 00:00:00), so "same day" answers still count as "after".
-- Date range: creation 2016-10-02 to 2018-08-31; answers up to 2018-10-29. No odd or out-of-range dates.
-- Decision (cleaning phase): no cleaning needed for the review dates.

-- Step 7: Orphan check: reviews whose order_id is missing from Orders
select count(*) orphanrecords
from clean.OrderReviews r
left join clean.Orders o
on r.order_id = o.order_id
where o.order_id is null;
-- FINDING: Orphan check OrderReviews -> Orders: 0 reviews without a matching order.
-- Safe to add FK OrderReviews.order_id -> Orders.order_id later.



-- ===== Table: clean.Products =====
-- Step 1: check column names and data types
exec sp_help 'clean.products'
-- FINDING: 9 columns, all nullable (including product_id). product_id and product_category_name
-- are nvarchar(50). All numeric columns are whole-number types (tinyint / smallint / int),
-- no float columns, so no decimal conversion is needed (weight is in grams, dimensions in cm).
-- NOTE: the source has a typo in two column names: product_name_lenght and product_description_lenght.
-- Decision (cleaning phase): rename both to *_length. product_id must become NOT NULL
-- before it can be a primary key (see constraints phase).

-- Step 2: count NULLs in each column
select count(*) totalrows,
count(case when product_id is null then 1 end) nullid,
count(case when product_category_name is null then 1 end) nullcategory,
count(case when product_description_lenght is null then 1 end) nulldescriptionlength,
count(case when product_height_cm is null then 1 end) nullheight,
count(case when product_name_lenght is null then 1 end) nullnamelength,
count(case when product_photos_qty is null then 1 end) nullphotosqty,
count(case when product_length_cm is null then 1 end) nulllength,
count(case when product_weight_g is null then 1 end) nullweight,
count(case when product_width_cm is null then 1 end) nullwidth
from clean.Products
-- FINDING: No NULLs in product_id (0 across 32,951 rows) -> safe to make NOT NULL, then PK.
-- FINDING: product_category_name, product_name_lenght, product_description_lenght and
-- product_photos_qty each have 610 NULLs (~1.9%).
-- FINDING: product_weight_g, product_length_cm, product_height_cm and product_width_cm each have 2 NULLs.
-- (Step 3 checks whether these NULLs sit in the same rows.)

-- Step 3: overlap check, do the NULLs sit in the same rows?
select 
count(case when product_category_name is null and product_description_lenght is null 
and product_name_lenght is null and product_photos_qty is null then 1 end) nulllisting,
count(case when product_height_cm is null and product_length_cm is null 
and product_weight_g is null and product_width_cm is null then 1 end) nulllphysical
from clean.Products
-- FINDING: The 610 listing NULLs are the same rows: all four columns (category, name length,
-- description length, photos qty) are NULL together in 610 rows, so a product is either missing
-- its whole listing info or none of it.
-- FINDING: The 2 physical NULLs are the same rows: weight and all three dimensions are NULL together in 2 rows.
-- (Step 4 checks whether these 2 rows are also part of the 610.)

-- Step 4: do the physical-NULL rows overlap with the listing-NULL rows?
SELECT
    COUNT(CASE WHEN product_category_name IS NULL AND product_weight_g IS NULL THEN 1 END) both_groups,
    COUNT(CASE WHEN product_category_name IS NULL AND product_weight_g IS NOT NULL THEN 1 END) listing_only,
    COUNT(CASE WHEN product_category_name IS NOT NULL AND product_weight_g IS NULL THEN 1 END) physical_only
FROM clean.products;
-- FINDING: The 2 physical NULL rows partly overlap with the 610 listing NULL rows:
-- 1 row is missing both groups, 609 rows are missing listing info only, 1 row is missing physical info only.
-- FINDING: Total distinct products with at least one NULL group = 611 (~1.85% of 32,951).
-- FINDING: The row missing both groups has no product attributes except product_id (candidate for exclusion).

-- Step 5: uniqueness check on product_id
select count(*) totalrows
from clean.Products
group by product_id
having count(*) >1
-- FINDING: No duplicated product_id (the GROUP BY ... HAVING COUNT(*) > 1 query returned no rows).
-- FINDING: Combined with 0 NULLs in product_id (Step 2), product_id is unique and non-null,
-- so it is a valid primary key candidate.

-- Step 6: leading/trailing spaces in text columns
select
count(case when DATALENGTH(product_id) <> DATALENGTH(RTRIM(LTRIM(product_id))) then 1 end ) badproductid,
count(case when DATALENGTH(product_category_name) <> DATALENGTH(RTRIM(LTRIM(product_category_name))) then 1 end ) badproductcategory
from clean.Products

-- step7 : check the category
select distinct product_category_name
from clean.Products
-- FINDING: 73 distinct non-NULL categories (+ NULL, the 610 rows from Step 2).
-- FINDING: All values look lowercase snake_case (Portuguese), no visible spelling variants.
-- NOTE: collation is case-insensitive, so DISTINCT can hide case variants (checked in the next step).
-- TO CHECK: near-duplicates (casa_conforto/casa_conforto_2, eletrodomesticos/eletrodomesticos_2,
-- artes/artes_e_artesanato, alimentos/alimentos_bebidas/bebidas) and missing translations.

-- Step 8: are there hidden case variants in product_category_name?
select 
count(distinct product_category_name) ,
count(distinct product_category_name collate Latin1_General_BIN)
from clean.Products
-- FINDING: COUNT(DISTINCT) = 73 under both the default (case-insensitive) collation and
-- Latin1_General_BIN, so there are no category names that differ only by upper/lower case.
-- FINDING: 73 distinct non-NULL categories (the NULL rows were counted in Step 2).

-- Step 9: zeros and negative values in the numeric columns
select
count(case when product_name_lenght = 0 then 1 end) zeronamelength,
count(case when product_description_lenght = 0 then 1 end) zerodeslength,
count(case when product_description_lenght <0 then 1 end) negativedeslength,
count(case when product_photos_qty = 0 then 1 end) zerophotos,
count(case when product_weight_g = 0 then 1 end) zeroweight,
count(case when product_weight_g <0 then 1 end) negativeweight,
count(case when product_length_cm = 0 then 1 end) zeronlength,
count(case when product_height_cm = 0 then 1 end) zeroheight,
count(case when product_width_cm = 0 then 1 end) zerowidth
from clean.Products
-- FINDING: product_weight_g = 0 in 4 rows. A zero weight is not a valid physical value,
-- so it is likely a placeholder for missing data (to be treated like NULL in cleaning).
-- FINDING: No zeros in name length, description length, photos qty, length and height.
-- FINDING: No negative values in weight or description length (tinyint columns cannot be negative).
-- FINDING: product_photos_qty has no zeros; products without photo info are stored as NULL (the 610 rows)
-- FINDING: No zeros in product_width_cm, so none of the three dimensions (length, height, width) contain zeros.

-- Step 10: look at the 4 rows with zero weight
select *
from clean.Products
where product_weight_g =0;
-- FINDING: All 4 rows are in category cama_mesa_banho, with identical dimensions (30 x 25 x 30 cm),
-- name length 48-53, description length 528-529 and 1 photo. They look like variants of the same product.
-- FINDING: A package of this size cannot weigh 0 g, so 0 is a placeholder for a missing weight, not a real value.
-- FINDING: These rows are not part of the 610 listing-NULL group (category and listing info are present).
-- FINDING: Total products with missing weight = 2 (NULL) + 4 (zero) = 6.
-- Decision: pending (likely treat 0 as NULL in cleaning, then decide whether to impute or keep as NULL).

-- Step 11: min / max of the numeric columns
select
    MIN(product_name_lenght) min_name_len, MAX(product_name_lenght) max_name_len,
    MIN(product_description_lenght) min_desc_len,MAX(product_description_lenght) max_desc_len,
    MIN(product_photos_qty) min_photos, MAX(product_photos_qty) max_photos,
    MIN(product_weight_g) min_weight, MAX(product_weight_g) max_weight,
    MIN(product_length_cm) min_length, MAX(product_length_cm) max_length,
    MIN(product_height_cm) min_height, MAX(product_height_cm) max_height,
    MIN(product_width_cm) , MAX(product_width_cm) max_width
from clean.Products
-- FINDING: name length 5-76, description length 4-3992, photos qty 1-20,
-- weight 0-40425 g, length 7-105 cm, height 2-105 cm, width 6-118 cm.
-- FINDING: No dimension reaches 255 (tinyint limit), so there is no sign of truncation at import.
-- FINDING: min weight = 0 confirms the 4 zero-weight rows (Step 9). Max weight ~40 kg looks plausible (large items).
-- FINDING: min name length = 5 and min description length = 4 are very short (to be reviewed).
-- TO CHECK: whether the largest weights are real (compare with dimensions and category).

-- Step 12: the 10 heaviest products, with dimensions and category
select top 10 *
from clean.Products
order by product_weight_g desc
-- FINDING: 9 of the 10 heaviest products have exactly 30000 g, across unrelated categories
-- (furniture, beauty, pet shop, sports, construction). A repeated round value suggests a cap or
-- default weight rather than measured weights (to be confirmed by counting frequencies).
-- FINDING: The heaviest product (40425 g, cama_mesa_banho) has dimensions 13 x 65 x 28 cm (~23.7 L),
-- which is implausible for bedding, so it is a suspicious value.
-- FINDING: A pet_shop product with height 2 cm and weight 30000 g is also implausible.
-- FINDING: Product ceeba7d5... has NULL category/listing info but has weight and dimensions,
-- so the 610 listing-NULL rows can still have physical data.
-- Decision: pending.

-- Step 13: frequency of the heaviest weights
SELECT product_weight_g, COUNT(*) n_products
FROM clean.products
WHERE product_weight_g >=20000
GROUP BY product_weight_g
-- FINDING: 30000 g appears 143 times, while neighbouring values appear 1-13 times each.
-- This spike, across unrelated categories (Step 12), suggests 30000 is a cap or default value,
-- not a measured weight.
-- FINDING: No weight exists between 29800 and 30000 other than 30000 itself, and the only value
-- above 30000 is 40425 (1 product), which is the suspicious bedding product from Step 12.
-- Decision: pending (options: keep as is and flag, treat 30000 as capped/uncertain, or exclude from weight analysis).

-- Step 14: the 10 most frequent weight values in the whole column
select top 10 product_weight_g , count(*) total
from clean.Products
group by product_weight_g
order by total desc

-- Step 15: categories of the products with weight = 30000 g
-- Goal: decide whether 30000 looks like a real weight or a cap/default value.
select product_category_name , count(*) products
from clean.Products
where product_weight_g = 30000
group by product_category_name
-- FINDING: The 143 products with weight = 30000 g are spread over 26 categories (+1 with NULL category).
-- Furniture (moveis_*) accounts for 44 of them, which is plausible for heavy items.
-- FINDING: Many are in categories where 30 kg is unlikely: beleza_saude (29, the largest group),
-- brinquedos, consoles_games, bebes (5), pet_shop (4).
-- This spread favours the "cap or default value" hypothesis over real weights, but it is not conclusive.
-- TO CHECK: compare package dimensions of these rows with those of other heavy products.

-- Step 16: package volume of the 30000 g group vs other heavy products (20000-29999 g)
select 
case when product_weight_g = 30000 then '3k' else '2k - 2.9k' end weight_group,
count(*) n_products,
min(cast(product_height_cm as int) * product_width_cm * product_length_cm) min_volume,
max(cast(product_height_cm as int) * product_width_cm * product_length_cm) max_volume,
avg(cast(product_height_cm as int) * product_width_cm * product_length_cm) avg_volume
from clean.Products
where product_weight_g between 20000 and 30000 
group by case when product_weight_g = 30000 then '3k' else '2k - 2.9k' end 
-- FINDING: 2k-2.9k group: min 352, max 296208, avg 110057. 30000 g group: min 352, max 294000, avg 194941.
-- FINDING: The 30000 g group has a LARGER average volume, so the "small packages" test does not
-- support the cap hypothesis. It does not confirm real weights either: if 30000 is a cap, the heaviest
-- (and bulkiest) products would also land there. The test cannot separate the two explanations.
-- FINDING: Both groups have min volume 352 cm3. A 20+ kg product in 352 cm3 implies ~57 g/cm3,
-- far denser than lead (~11 g/cm3), so at least one weight or dimension is wrong.

-- Step 17: heavy products with a very small volume (physically implausible)
-- density = weight / volume (g per cm3). Real products are rarely above ~10 g/cm3.
select product_id, product_category_name, product_weight_g,
       product_length_cm, product_height_cm, product_width_cm,
       cast(product_weight_g as float) /
       (cast(product_height_cm as int) * product_width_cm * product_length_cm) density_g_cm3
from clean.Products
where product_weight_g >= 20000
  and cast(product_weight_g as float) /
      (cast(product_height_cm as int) * product_width_cm * product_length_cm) > 10
order by density_g_cm3 desc
-- 1) 2 NULLs: keep as NULL.
-- 2) 4 rows with weight = 0 (placeholder, Step 9-10): set to NULL in clean.
-- 3) 143 rows with weight = 30000 (spike, Step 13): keep the value, but flag it as suspect.
--    The data cannot tell whether it is a cap or a real weight, and the cleaning decision is the same either way.
-- 4) 4 implausible-density rows (Step 17) and the 40425 g row (Step 12): also flag as suspect.
-- Flagged rows are kept (they have valid sales data) and excluded only from weight-based analysis.

-- Step 18: categories in products with no match in the translation table
select p.product_category_name , count(*) as n_products
from clean.Products p
left join clean.CategoryTranslation t
on t.CategoryName = p.product_category_name
where t.CategoryName is null
group by p.product_category_name
-- FINDING: 2 categories have no translation: pc_gamer (3 products) and
-- portateis_cozinha_e_preparadores_de_alimentos (10 products), 13 products in total.
-- FINDING: The 610 NULL-category products also appear in the unmatched rows because a NULL never matches in a join
-- (already counted in Step 2, not a new problem).
-- IMPACT: an INNER JOIN with the translation table would silently drop these 623 products.
-- DECISION: use LEFT JOIN when translating categories; add the 2 missing translations to the translation table in clean
-- (pc_gamer -> pc_gamer, portateis_... -> portable_kitchen_and_food_preparers). Keep the 610 NULLs as NULL.



-- Step 1: column data types of clean.sellers
exec sp_help 'clean.sellers'
-- FINDING: 4 columns (seller_id, seller_zip_code_prefix, seller_city, seller_state), all nullable, no PK.
-- FINDING: seller_zip_code_prefix is int, so leading zeros are lost (e.g. 01001 -> 1001).
--          A zip prefix is a code, not a number; keep this in mind when joining with geolocation.
-- FINDING: seller_state is nvarchar(100) but state codes are 2 characters (to check lengths).
-- FINDING: collation is case-insensitive (CI), so DISTINCT/GROUP BY can hide case variants.

-- Step 2: NULL profiling on clean.sellers
select 
count(case when seller_id is null then 1 end) nullid,
count(case when seller_zip_code_prefix is null then 1 end) nullprefix,
count(case when seller_city is null then 1 end) nullcity,
count(case when seller_state is null then 1 end) nullstate
from clean.Sellers
-- FINDING: 0 NULLs in seller_id, seller_zip_code_prefix, seller_city and seller_state.
-- NOTE: no NULLs does not mean no missing data; empty strings or placeholder values are checked in the text-column steps.

-- Step 3: uniqueness check on seller_id
select seller_id , count(*) total
from clean.Sellers
group by seller_id
having count(*) >1    
-- FINDING: No duplicated seller_id (the GROUP BY ... HAVING COUNT(*) > 1 query returned no rows).
-- FINDING: Together with 0 NULLs (Step 2), seller_id is unique and non-null, so it is a valid primary key candidate.

-- Step 4: leading/trailing spaces in the text columns of clean.sellers
select
count(case when DATALENGTH(seller_id)<> DATALENGTH(RTRIM(LTRIM(seller_id))) then 1 end) bad_id,
count(case when DATALENGTH(seller_city)<> DATALENGTH(RTRIM(LTRIM(seller_city))) then 1 end) bad_city,
count(case when DATALENGTH(seller_state)<> DATALENGTH(RTRIM(LTRIM(seller_state))) then 1 end) bad_state
from clean.Sellers
-- FINDING: 0 values with leading/trailing spaces in seller_id, seller_city and seller_state.

-- Step 5:seller_state: values, counts, length, case variants
select seller_state collate Latin1_General_BIN state_exact, count(*) total , len(seller_state) len 
from clean.Sellers
group by seller_state collate Latin1_General_BIN , LEN(seller_state)
-- FINDING: GROUP BY with Latin1_General_BIN returns the same 23 rows as the default collation,
-- all uppercase with length 2, so there are no case variants.
-- FINDING: seller_state is clean (no NULLs, no spaces, valid codes, no case variants). No cleaning needed.

-- Step 7: case variants in seller_city
select count(distinct seller_city) ignoring , count(distinct seller_city collate Latin1_General_BIN) exact
from clean.Sellers
-- FINDING: COUNT(DISTINCT seller_city) = 611 under both the default (case-insensitive) collation and
-- Latin1_General_BIN, so no city is written with different upper/lower case.
-- NOTE: this does not check spelling or other characters in the city names (next step).

-- Step 8: city values containing anything other than lowercase letters and spaces
select seller_city, count(*) n_sellers
from clean.Sellers
where seller_city collate Latin1_General_BIN like '%[^a-z ]%'
group by seller_city
order by n_sellers desc
-- FINDING: 28 distinct values (34 sellers, ~1.1% of 3095) contain characters other than a-z and space.
-- FINDING: 21 values (23 sellers) hold city + state/country in one field
--          (e.g. 'sao paulo - sp', 'pinhais/pr', 'novo hamburgo, rio grande do sul, brasil').
-- FINDING: 'santa barbara d''oeste' (4) and 'santa barbara d´oeste' (2) are the same city written with
--          different apostrophe characters.
-- FINDING: 'são paulo' differs from 'sao paulo' only by an accent; the collation is accent-sensitive (AS),
--          so they count as different cities.
-- FINDING: 2 values are not cities: an email address and a number ('04482255').
-- IMPACT: the same city is split across several values (counts per city are understated).
-- DECISION (pending, to apply in clean): keep the part before the separator (/ - ,) as the city,
--          replace d´oeste with d'oeste, remove the accent in 'são paulo',
--          set the email and the number to NULL.

-- Step 9: candidate misspellings in seller_city
select soundex(seller_city) as sound_code, seller_city, count(*) as n_sellers
from clean.Sellers
where soundex(seller_city) in (
    select soundex(seller_city)
    from clean.Sellers
    group by soundex(seller_city)
    having count(distinct seller_city) > 1
)
group by soundex(seller_city), seller_city
order by sound_code, n_sellers desc
-- FINDING: ~20 values (1 seller each) are misspellings of a frequent city, e.g.
--          'belo horizont', 'cascavael', 'floranopolis', 'garulhos', 'mogi das cruses', 'sando andre',
--          'tabao da serra', 'sao paluo', 'sao paulop', 'sao pauo', 'riberao preto', 'portoferreira'.
-- FINDING: 3 values have a double space inside the name ('sao  paulo', 'ferraz de  vasconcelos',
--          'sao  jose dos pinhais'); not caught by the trim check (Step 4), which only looks at the ends.
-- FINDING: state appended to the city without a separator ('brasilia df', 'angra dos reis rj',
--          'aguas claras df', 'sao paulo sp'); not caught by Step 8 (letters and spaces only).
-- FINDING: values that are not cities: 'sp' (4 sellers), 'centro', 'minas gerais'; 'sbc' is an abbreviation.
-- NOTE: SOUNDEX only returns candidates sharing a code, so this list is not exhaustive, and many groups are
--       different real cities (false positives, e.g. 'imbituba' vs 'imbituva').
-- DECISION (pending, to apply in clean): build a small mapping table (city_raw -> city_clean) for the confirmed
--          cases in Steps 8 and 9, instead of generic string rules. Set non-city values ('sp', 'centro',
--          'minas gerais', the email and the number) to NULL.



-- ===== Table: clean.CategoryTranslation =====
-- Step 1: check column names and data types
exec sp_help 'clean.CategoryTranslation'
-- FINDING: 2 columns (CategoryName, CategoryNameEnglish), both nvarchar(100), nullable, no PK.
-- FINDING: columns were renamed versus the source file (CategoryName = Portuguese name used to join with products).
-- FINDING: collation is case-insensitive (CI); no numeric columns, so no zero/min/max checks needed.

-- Step 2: row count and NULL profiling on clean.CategoryTranslation
select count(*) total , 
count(case when CategoryName is null then 1 end) nullname,
count(case when CategoryNameEnglish is null then 1 end) nullnameenglish
from clean.CategoryTranslation
-- FINDING: 72 rows, 0 NULLs in CategoryName and CategoryNameEnglish.
-- NOTE: the source table is expected to have ~71 rows (from memory); the extra row may be a header row
--       imported as data (to be checked in the next step).

-- Step 3: view the whole translation table
select CategoryName, CategoryNameEnglish
from clean.CategoryTranslation
order by CategoryName   
-- FINDING: confirmed, a row with CategoryName = 'product_category_name' and
--          CategoryNameEnglish = 'product_category_name_english' exists, so the 72 rows are
--          71 real categories + 1 header row imported as data.
-- DECISION (pending, to apply in clean): delete the header row.

-- Step 4: uniqueness, case variants and spaces in clean.CategoryTranslation
select CategoryName , count(distinct CategoryName) ignored,
count(distinct CategoryName collate Latin1_General_BIN) exact,count(*) total
from clean.CategoryTranslation
group by CategoryName
having count(*) >1
-- FINDING: GROUP BY CategoryName HAVING COUNT(*) > 1 returned no rows, so CategoryName is unique:
--          no repeated names, no names that differ only by upper/lower case, and none that differ only by trailing spaces
--          (the collation is case-insensitive and ignores trailing spaces in comparisons).
-- FINDING: the 72 rows are 72 distinct names (71 categories + the header row).
-- NOTE: a leading space is not caught by this check, and CategoryNameEnglish is not covered (next step).

-- Step 5: leading/trailing spaces in both columns of clean.CategoryTranslation
select 
count(case when DATALENGTH(CategoryName)<> DATALENGTH(LTRIM(RTRIM((categoryname)))) then 1 end) badname,
count(case when DATALENGTH(CategoryNameEnglish)<> DATALENGTH(LTRIM(RTRIM((CategoryNameEnglish)))) then 1 end) badnameenglish
from clean.CategoryTranslation
-- FINDING: 0 values with leading/trailing spaces in CategoryName and CategoryNameEnglish.



-- ===== Table: clean.geolocation =====
-- Step 1: check column names and data types
exec sp_help 'clean.geolocation'
-- FINDING: 5 columns, all nullable, no PK.
-- FINDING: geolocation_zip_code_prefix is varchar(50), while sellers.seller_zip_code_prefix is int.
--          Joining them forces an implicit varchar -> int conversion: '01046' matches 1046, but any non-numeric
--          value would raise a conversion error, and the conversion can slow the join on a large table.
--          (Earlier note in sellers said to check that the types match: they do not.)
-- FINDING: geolocation_lat / geolocation_lng are decimal(18,10), enough precision for Brazilian coordinates.
-- FINDING: no unique key is expected (several rows per zip prefix); exact duplicate rows will be checked instead.
-- FINDING: collation is case-insensitive (CI) on the text columns

-- Step 2: row count and NULL profiling on clean.geolocation
select 
count(case when geolocation_zip_code_prefix is null then 1 end) nullcode,
count(case when geolocation_city is null then 1 end) nullcity,
count(case when geolocation_lng is null then 1 end) nulllng,
count(case when geolocation_state is null then 1 end) nullstate,
count(case when geolocation_lat is null then 1 end) nulllat
from clean.geolocation
-- FINDING: 0 NULLs in geolocation_zip_code_prefix, geolocation_lat, geolocation_lng,
--          geolocation_city and geolocation_state.
-- NOTE: no NULLs does not mean no missing data; placeholder values are checked in the next steps.

-- Step 3a: length of geolocation_zip_code_prefix
select count(*) shortcodelength
from clean.geolocation
where len(geolocation_zip_code_prefix) <5
-- FINDING: 0 rows with LEN(geolocation_zip_code_prefix) < 5, so the leading zero is preserved here
--          (unlike sellers.seller_zip_code_prefix, which is int and lost the zero in 1027 rows).
-- NOTE: LEN ignores trailing spaces; length > 5, non-digit characters and trailing spaces are checked next.