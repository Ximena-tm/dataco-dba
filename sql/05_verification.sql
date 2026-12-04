-- Verification of the load and of the normalization (blocks A to F).

-- A. Row counts  [department 11, category 51, product 122, region 23, shipping_mode 4,
--    location 4120, customer 20652, orders 65752, order_item 180519, web_visit 469977,
--    vw_order_full 65752, vw_web_visit_deduplicated 466728]
SELECT 'department' AS table_name, count(*) AS row_count FROM department
UNION ALL SELECT 'category', count(*) FROM category
UNION ALL SELECT 'product', count(*) FROM product
UNION ALL SELECT 'region', count(*) FROM region
UNION ALL SELECT 'shipping_mode', count(*) FROM shipping_mode
UNION ALL SELECT 'location', count(*) FROM location
UNION ALL SELECT 'customer', count(*) FROM customer
UNION ALL SELECT 'orders', count(*) FROM orders
UNION ALL SELECT 'order_item', count(*) FROM order_item
UNION ALL SELECT 'web_visit', count(*) FROM web_visit
UNION ALL SELECT 'vw_order_full (view)', count(*) FROM vw_order_full
UNION ALL SELECT 'vw_web_visit_deduplicated (view)', count(*) FROM vw_web_visit_deduplicated;

-- B. Orphans  [0 in all five rows]
SELECT 'web_visit without product' AS check_name, count(*) AS rows_found
FROM web_visit v LEFT JOIN product p ON p.product_id = v.product_id
WHERE p.product_id IS NULL
UNION ALL SELECT 'orders without items', count(*)
FROM orders o LEFT JOIN order_item i ON i.order_id = o.order_id
WHERE i.order_item_id IS NULL
UNION ALL SELECT 'items without order', count(*)
FROM order_item i LEFT JOIN orders o ON o.order_id = i.order_id
WHERE o.order_id IS NULL
UNION ALL SELECT 'items without product', count(*)
FROM order_item i LEFT JOIN product p ON p.product_id = i.product_id
WHERE p.product_id IS NULL
UNION ALL SELECT 'orders without customer', count(*)
FROM orders o LEFT JOIN customer c ON c.customer_id = o.customer_id
WHERE c.customer_id IS NULL;

-- C. Rebuild the original file by joining the tables and compare it with staging.ventas
--    [0 and 0]
WITH t AS (
  SELECT i.order_item_id, f.order_id, f.customer_id, i.product_id, i.quantity,
         i.unit_price, i.discount, i.profit,
         f.order_status, f.payment_type, f.shipping_mode, f.delivery_status,
         f.scheduled_shipping_days, f.late_delivery_risk, f.order_date, f.shipping_date,
         pr.product_name, pr.category_id, c.first_name,
         l.city, l.country, r.region_name
  FROM order_item i
  JOIN vw_order_full f ON f.order_id = i.order_id
  JOIN product pr      ON pr.product_id = i.product_id
  JOIN customer c      ON c.customer_id = f.customer_id
  JOIN location l      ON l.location_id = f.destination_location_id
  JOIN region r        ON r.region_id = l.region_id),
s AS (
  SELECT order_item_id, order_id, customer_id, product_card_id, order_item_quantity,
         ROUND(order_item_product_price::numeric, 2),
         ROUND(order_item_discount::numeric, 2),
         ROUND(order_profit_per_order::numeric, 2),
         clean_text(order_status), clean_text(type), clean_text(shipping_mode),
         clean_text(delivery_status), days_for_shipment_scheduled, late_delivery_risk,
         TO_TIMESTAMP(order_date_dateorders, 'MM/DD/YYYY HH24:MI')::timestamp,
         TO_TIMESTAMP(shipping_date_dateorders, 'MM/DD/YYYY HH24:MI')::timestamp,
         clean_text(product_name), category_id, clean_text(customer_fname),
         clean_text(order_city), clean_text(order_country), clean_text(order_region)
  FROM staging.ventas)
SELECT (SELECT count(*) FROM (SELECT * FROM t EXCEPT SELECT * FROM s) x)
         AS in_tables_not_in_staging,
       (SELECT count(*) FROM (SELECT * FROM s EXCEPT SELECT * FROM t) y)
         AS in_staging_not_in_tables;

-- D. Web visits  [469977, 466728 and 3249]
SELECT (SELECT count(*) FROM web_visit) AS all_visits,
       (SELECT count(*) FROM vw_web_visit_deduplicated) AS without_repeats,
       (SELECT count(*) FROM web_visit)
         - (SELECT count(*) FROM vw_web_visit_deduplicated) AS exact_repeats;

-- E. Data quality and derived columns  [0 in every row]
SELECT 'states that look like a number' AS check_name, count(*) AS rows_found
FROM location WHERE state ~ '^[0-9]+$'
UNION ALL SELECT 'US / Puerto Rico states left as abbreviation', count(*)
FROM location WHERE country IN ('Estados Unidos', 'Puerto Rico') AND length(state) = 2
UNION ALL SELECT 'customers without a 5-digit ZIP code', count(*)
FROM customer WHERE zip_code IS NULL OR zip_code !~ '^[0-9]{5}$'
UNION ALL SELECT 'actual_shipping_days differs from the source', count(*)
FROM order_item i
JOIN vw_order_full f ON f.order_id = i.order_id
JOIN staging.ventas s ON s.order_item_id = i.order_item_id
WHERE f.actual_shipping_days <> s.days_for_shipping_real
UNION ALL SELECT 'gross_sales differs from the source by more than 0.011', count(*)
FROM vw_order_details_enriched e JOIN staging.ventas s ON s.order_item_id = e.order_item_id
WHERE ABS(e.gross_sales - s.sales) > 0.011
UNION ALL SELECT 'net_sales differs from the source by more than 0.011', count(*)
FROM vw_order_details_enriched e JOIN staging.ventas s ON s.order_item_id = e.order_item_id
WHERE ABS(e.net_sales - s.order_item_total) > 0.011
UNION ALL SELECT 'late_delivery_risk (derived) differs from the source', count(*)
FROM order_item i
JOIN vw_order_full f ON f.order_id = i.order_id
JOIN staging.ventas s ON s.order_item_id = i.order_item_id
WHERE f.late_delivery_risk <> s.late_delivery_risk;

-- F. Constraints  [constraints = 29 on PostgreSQL 16, not_validated = 0]
SELECT count(*) AS constraints,
       count(*) FILTER (WHERE NOT convalidated) AS not_validated
FROM pg_constraint
WHERE connamespace = 'public'::regnamespace;
