-- Loads the normalized tables from staging, in dependency order.
-- Run once on empty tables (02_ddl.sql). Stops with an error if an assumption fails.

-- 0. GUARDS: the load assumes these facts. If one fails, nothing is loaded.
DO $$
DECLARE n BIGINT;
BEGIN
  SELECT count(*) INTO n FROM staging.ventas;
  IF n <> 180519 THEN RAISE EXCEPTION 'staging.ventas has % rows (expected 180519)', n; END IF;
  SELECT count(*) INTO n FROM staging.visitas;
  IF n <> 469977 THEN RAISE EXCEPTION 'staging.visitas has % rows (expected 469977)', n; END IF;

  -- DISTINCT ON below picks one row per key: that is only safe if the key
  -- really determines the attributes (functional dependencies with 0 violations).
  IF EXISTS (SELECT 1 FROM staging.ventas GROUP BY customer_id HAVING count(DISTINCT
       (customer_fname, customer_lname, customer_segment, customer_street, customer_city,
        customer_state, customer_country, customer_zipcode, latitude, longitude)) > 1)
  THEN RAISE EXCEPTION 'customer_id does not determine the customer attributes'; END IF;

  IF EXISTS (SELECT 1 FROM staging.ventas GROUP BY order_id HAVING count(DISTINCT
       (customer_id, order_date_dateorders, shipping_date_dateorders, order_status, type,
        shipping_mode, delivery_status, order_city, order_state, order_country, order_region))
       > 1)
  THEN RAISE EXCEPTION 'order_id does not determine the order attributes'; END IF;

  IF EXISTS (SELECT 1 FROM staging.ventas GROUP BY product_card_id HAVING count(DISTINCT
       (product_name, product_price, product_image, category_id)) > 1)
  THEN RAISE EXCEPTION 'product_card_id does not determine the product attributes'; END IF;

  IF EXISTS (SELECT 1 FROM staging.ventas GROUP BY category_id HAVING count(DISTINCT
       (category_name, department_id)) > 1)
  THEN RAISE EXCEPTION 'category_id does not determine name and department'; END IF;

  IF EXISTS (SELECT 1 FROM staging.ventas GROUP BY department_id
             HAVING count(DISTINCT department_name) > 1)
  THEN RAISE EXCEPTION 'department_id does not determine the name'; END IF;

  IF EXISTS (SELECT 1 FROM staging.ventas GROUP BY shipping_mode
             HAVING count(DISTINCT days_for_shipment_scheduled) > 1)
  THEN RAISE EXCEPTION 'shipping_mode does not determine the scheduled days'; END IF;

  IF EXISTS (SELECT 1 FROM staging.ventas
             WHERE late_delivery_risk IS DISTINCT FROM
                   (CASE WHEN delivery_status = 'Late delivery' THEN 1 ELSE 0 END))
  THEN RAISE EXCEPTION 'late_delivery_risk is not derivable from delivery_status'; END IF;
END $$;

-- 1. department
INSERT INTO department (department_id, department_name)
SELECT DISTINCT department_id, clean_text(department_name)
FROM staging.ventas;

-- 2. category
INSERT INTO category (category_id, category_name, department_id)
SELECT DISTINCT category_id, clean_text(category_name), department_id
FROM staging.ventas;

-- 3a. product (the 118 products sold)
INSERT INTO product (product_id, product_name, catalog_price, image_url, category_id, source_origin)
SELECT DISTINCT product_card_id, clean_text(product_name),
       ROUND(product_price::numeric, 2), clean_text(product_image), category_id, 'sales'
FROM staging.ventas;

-- 3b. product (names that appear only in the web logs; ids from 10001).
--     They are NOT merged with other products: they enter as new products.
--     Category comes from the log only when its name matches a single category id.
WITH new_products AS (
  SELECT clean_text(product) AS product_name,
         MIN(LOWER(clean_text(category))) AS cat
  FROM staging.visitas
  WHERE LOWER(clean_text(product)) NOT IN (SELECT LOWER(product_name) FROM product)
  GROUP BY 1
),
unique_category AS (
  SELECT LOWER(category_name) AS n, MIN(category_id) AS category_id
  FROM category GROUP BY 1 HAVING COUNT(*) = 1
)
INSERT INTO product (product_id, product_name, catalog_price, image_url, category_id, source_origin)
SELECT 10000 + ROW_NUMBER() OVER (ORDER BY np.product_name),
       np.product_name, NULL, NULL, uc.category_id, 'inferred_logs'
FROM new_products np
LEFT JOIN unique_category uc ON uc.n = np.cat;

-- 4. region
INSERT INTO region (region_name, market)
SELECT DISTINCT clean_text(order_region), clean_text(market)
FROM staging.ventas;

-- 5. shipping_mode
INSERT INTO shipping_mode (mode_name, scheduled_days)
SELECT DISTINCT clean_text(shipping_mode), days_for_shipment_scheduled
FROM staging.ventas;

-- 6. Geography cleaning (temporary tables, used by location, customer and orders)
--    US states: abbreviations (customers) and Spanish names (destinations) become
--    the English full name, so "CA" and "California" are the same place.
CREATE TEMP TABLE us_state_map (
  abbr TEXT PRIMARY KEY, name_en TEXT NOT NULL, name_es TEXT NOT NULL);
INSERT INTO us_state_map (abbr, name_en, name_es) VALUES
('AL','Alabama','Alabama'),('AK','Alaska','Alaska'),('AZ','Arizona','Arizona'),
('AR','Arkansas','Arkansas'),('CA','California','California'),('CO','Colorado','Colorado'),
('CT','Connecticut','Connecticut'),('DE','Delaware','Delaware'),
('DC','District of Columbia','Distrito de Columbia'),('FL','Florida','Florida'),
('GA','Georgia','Georgia'),('HI','Hawaii','Hawái'),('ID','Idaho','Idaho'),
('IL','Illinois','Illinois'),('IN','Indiana','Indiana'),('IA','Iowa','Iowa'),
('KS','Kansas','Kansas'),('KY','Kentucky','Kentucky'),('LA','Louisiana','Luisiana'),
('ME','Maine','Maine'),('MD','Maryland','Maryland'),('MA','Massachusetts','Massachusetts'),
('MI','Michigan','Michigan'),('MN','Minnesota','Minnesota'),('MS','Mississippi','Misisipi'),
('MO','Missouri','Misuri'),('MT','Montana','Montana'),('NE','Nebraska','Nebraska'),
('NV','Nevada','Nevada'),('NH','New Hampshire','Nuevo Hampshire'),
('NJ','New Jersey','Nueva Jersey'),('NM','New Mexico','Nuevo México'),
('NY','New York','Nueva York'),('NC','North Carolina','Carolina del Norte'),
('ND','North Dakota','Dakota del Norte'),('OH','Ohio','Ohio'),('OK','Oklahoma','Oklahoma'),
('OR','Oregon','Oregón'),('PA','Pennsylvania','Pensilvania'),('RI','Rhode Island','Rhode Island'),
('SC','South Carolina','Carolina del Sur'),('SD','South Dakota','Dakota del Sur'),
('TN','Tennessee','Tennessee'),('TX','Texas','Texas'),('UT','Utah','Utah'),
('VT','Vermont','Vermont'),('VA','Virginia','Virginia'),('WA','Washington','Washington'),
('WV','West Virginia','Virginia Occidental'),('WI','Wisconsin','Wisconsin'),
('WY','Wyoming','Wyoming'),('PR','Puerto Rico','Puerto Rico');

-- Customers: one row per customer. Three customers have their fields shifted
-- (the ZIP code sits in "state", the state abbreviation in "city" and the city
-- in "street"); they are repaired here without hard-coded ids.
CREATE TEMP TABLE tmp_customer AS
WITH c0 AS (
  SELECT DISTINCT ON (customer_id)
         customer_id,
         clean_text(customer_fname)   AS first_name,
         clean_text(customer_lname)   AS last_name,
         clean_text(customer_segment) AS segment,
         clean_text(customer_street)  AS street,
         clean_text(customer_city)    AS city,
         clean_text(customer_state)   AS state_raw,
         CASE WHEN clean_text(customer_country) = 'EE. UU.'
              THEN 'Estados Unidos' ELSE clean_text(customer_country) END AS country,
         CASE WHEN customer_zipcode IS NULL THEN NULL
              WHEN LENGTH(CAST(customer_zipcode AS BIGINT)::TEXT) < 5
                   THEN LPAD(CAST(customer_zipcode AS BIGINT)::TEXT, 5, '0')
              ELSE CAST(customer_zipcode AS BIGINT)::TEXT END AS zip_code,
         ROUND(latitude::numeric, 6)  AS latitude,
         ROUND(longitude::numeric, 6) AS longitude
  FROM staging.ventas
  ORDER BY customer_id
),
c1 AS (
  SELECT customer_id, first_name, last_name, segment, country, latitude, longitude,
         (state_raw ~ '^[0-9]{5}$') AS was_shifted,
         CASE WHEN state_raw ~ '^[0-9]{5}$' THEN NULL       ELSE street    END AS street,
         CASE WHEN state_raw ~ '^[0-9]{5}$' THEN street     ELSE city      END AS city,
         CASE WHEN state_raw ~ '^[0-9]{5}$' THEN city       ELSE state_raw END AS state_raw,
         CASE WHEN state_raw ~ '^[0-9]{5}$' THEN state_raw  ELSE zip_code  END AS zip_code
  FROM c0
)
SELECT c1.customer_id, c1.first_name, c1.last_name, c1.segment, c1.street, c1.city,
       COALESCE(m.name_en, c1.state_raw) AS state,
       c1.country, c1.zip_code, c1.latitude, c1.longitude, c1.was_shifted
FROM c1
LEFT JOIN us_state_map m
  ON m.abbr = c1.state_raw AND c1.country IN ('Estados Unidos', 'Puerto Rico');

-- Guard for the repair: the recovered city must be the city that the other
-- customers with the same ZIP code and state already have.
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM tmp_customer s WHERE s.was_shifted AND NOT EXISTS (
       SELECT 1 FROM tmp_customer o
       WHERE NOT o.was_shifted AND o.zip_code = s.zip_code
         AND o.city = s.city AND o.state = s.state))
  THEN RAISE EXCEPTION 'a repaired customer does not match the city of its ZIP code'; END IF;
END $$;

-- Order destinations: one row per order, same state translation
CREATE TEMP TABLE tmp_order_dest AS
SELECT DISTINCT ON (v.order_id)
       v.order_id,
       clean_text(v.order_city) AS city,
       COALESCE(m.name_en, clean_text(v.order_state)) AS state,
       clean_text(v.order_country) AS country,
       clean_text(v.order_region)  AS region_name
FROM staging.ventas v
LEFT JOIN us_state_map m
  ON m.name_es = clean_text(v.order_state)
 AND clean_text(v.order_country) = 'Estados Unidos'
ORDER BY v.order_id;

-- 7. location: destinations (with region) and customer residences (region if the
--    same place is also a destination)
INSERT INTO location (city, state, country, region_id)
SELECT DISTINCT ON (x.city, x.state, x.country) x.city, x.state, x.country, x.region_id
FROM (
  SELECT d.city, d.state, d.country, r.region_id
  FROM tmp_order_dest d JOIN region r ON r.region_name = d.region_name
  UNION ALL
  SELECT c.city, c.state, c.country, NULL::INT FROM tmp_customer c
) x
ORDER BY x.city, x.state, x.country, x.region_id NULLS LAST;

-- 8. customer (email and phone are filled by etl/faker_contacts.py)
INSERT INTO customer (customer_id, first_name, last_name, segment, street, zip_code,
                      latitude, longitude, location_id)
SELECT c.customer_id, c.first_name, c.last_name, c.segment, c.street, c.zip_code,
       c.latitude, c.longitude, l.location_id
FROM tmp_customer c
JOIN location l
  ON l.city  IS NOT DISTINCT FROM c.city
 AND l.state IS NOT DISTINCT FROM c.state
 AND l.country = c.country;

-- 9. orders
INSERT INTO orders (order_id, customer_id, order_date, shipping_date, order_status,
                    payment_type, shipping_mode_id, delivery_status, destination_location_id)
SELECT DISTINCT ON (v.order_id)
       v.order_id, v.customer_id,
       TO_TIMESTAMP(v.order_date_dateorders,    'MM/DD/YYYY HH24:MI')::timestamp,
       TO_TIMESTAMP(v.shipping_date_dateorders, 'MM/DD/YYYY HH24:MI')::timestamp,
       clean_text(v.order_status), clean_text(v.type),
       sm.shipping_mode_id, clean_text(v.delivery_status), l.location_id
FROM staging.ventas v
JOIN shipping_mode sm ON sm.mode_name = clean_text(v.shipping_mode)
JOIN tmp_order_dest d ON d.order_id = v.order_id
JOIN location l
  ON l.city  IS NOT DISTINCT FROM d.city
 AND l.state IS NOT DISTINCT FROM d.state
 AND l.country = d.country
ORDER BY v.order_id;

-- 10. order_item
INSERT INTO order_item (order_item_id, order_id, product_id, quantity, unit_price, discount, profit)
SELECT order_item_id, order_id, product_card_id, order_item_quantity,
       ROUND(order_item_product_price::numeric, 2),
       ROUND(order_item_discount::numeric, 2),
       ROUND(order_profit_per_order::numeric, 2)
FROM staging.ventas;

-- 11. web_visit (all 469,977 rows; exact repeats are kept, see vw_web_visit_deduplicated)
INSERT INTO web_visit (product_id, visit_timestamp, ip_address, event_type)
SELECT p.product_id,
       TO_TIMESTAMP(l."date", 'MM/DD/YYYY HH24:MI')::timestamp,
       l.ip::inet,
       CASE WHEN l.url LIKE '%/add_to_cart' THEN 'add_to_cart' ELSE 'view' END
FROM staging.visitas l
JOIN product p ON LOWER(p.product_name) = LOWER(clean_text(l.product));

ANALYZE;
