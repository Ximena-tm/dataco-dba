-- 1. DEPARTMENT
INSERT INTO department (department_id, department_name)
SELECT DISTINCT department_id::INT, clean_text(department_name)
FROM staging.ventas;

-- 2. CATEGORY
INSERT INTO category (category_id, category_name, department_id)
SELECT DISTINCT category_id::INT, clean_text(category_name), department_id::INT
FROM staging.ventas;

-- 3. PRODUCT (Ventas + 4 inferidos de logs desde ID 10001, Regla L06)
INSERT INTO product (product_id, product_name, catalog_price, image_url, category_id, source_origin)
SELECT DISTINCT 
    product_card_id::INT,
    clean_text(product_name),
    product_price::NUMERIC(10,2),
    clean_text(product_image),
    category_id::INT,
    'sales'
FROM staging.ventas;

WITH missing_products AS (
    SELECT DISTINCT clean_text(product) AS p_name
    FROM staging.visitas v
    WHERE NOT EXISTS (
        SELECT 1 FROM product p 
        WHERE LOWER(p.product_name) = LOWER(clean_text(v.product))
    )
)
INSERT INTO product (product_id, product_name, catalog_price, image_url, category_id, source_origin)
SELECT 
    10000 + ROW_NUMBER() OVER (ORDER BY p_name),
    p_name, NULL, NULL, NULL, 'inferred_logs'
FROM missing_products;

-- 4. REGION (Regla A07)
INSERT INTO region (region_name, market)
SELECT DISTINCT clean_text(order_region), clean_text(market)
FROM staging.ventas
WHERE clean_text(order_region) IS NOT NULL;

-- 5. LOCATION (Unificando residencias de clientes y destinos de pedidos, Regla A13 y A16)
WITH all_locations AS (
    SELECT DISTINCT
        clean_text(customer_city) AS city,
        clean_text(customer_state) AS state,
        CASE WHEN clean_text(customer_country) = 'EE. UU.' THEN 'Estados Unidos' 
             ELSE clean_text(customer_country) END AS country,
        NULL::TEXT AS region_name
    FROM staging.ventas
    UNION
    SELECT DISTINCT
        clean_text(order_city) AS city,
        clean_text(order_state) AS state,
        CASE WHEN clean_text(order_country) = 'EE. UU.' THEN 'Estados Unidos' 
             ELSE clean_text(order_country) END AS country,
        clean_text(order_region) AS region_name
    FROM staging.ventas
)
INSERT INTO location (city, state, country, region_id)
SELECT DISTINCT ON (al.city, al.state, al.country)
    al.city, al.state, al.country, r.region_id
FROM all_locations al
LEFT JOIN region r ON r.region_name = al.region_name
ORDER BY al.city, al.state, al.country, r.region_id NULLS LAST;

-- 6. CUSTOMER (Código postal con LPAD a 5 dígitos, Regla A02)
INSERT INTO customer (
    customer_id, first_name, last_name, segment, street, zip_code, 
    latitude, longitude, location_id
)
SELECT DISTINCT ON (v.customer_id)
    v.customer_id::INT,
    clean_text(v.customer_fname),
    clean_text(v.customer_lname),
    clean_text(v.customer_segment),
    clean_text(v.customer_street),
    LPAD(v.customer_zipcode::BIGINT::TEXT, 5, '0'),
    v.latitude::NUMERIC(9,6),
    v.longitude::NUMERIC(9,6),
    l.location_id
FROM staging.ventas v
JOIN location l ON 
    l.city IS NOT DISTINCT FROM clean_text(v.customer_city) AND
    l.state IS NOT DISTINCT FROM clean_text(v.customer_state) AND
    l.country = CASE WHEN clean_text(v.customer_country) = 'EE. UU.' THEN 'Estados Unidos' 
                     ELSE clean_text(v.customer_country) END;

-- 7. ORDERS (Parseo de fechas M/D/YYYY H:MM, Regla A01)
INSERT INTO orders (
    order_id, customer_id, order_date, shipping_date, order_status, 
    payment_type, shipping_mode, delivery_status, scheduled_shipping_days, 
    late_delivery_risk, destination_location_id
)
SELECT DISTINCT ON (v.order_id)
    v.order_id::INT,
    v.customer_id::INT,
    TO_TIMESTAMP(v.order_date_dateorders, 'MM/DD/YYYY HH24:MI'),
    TO_TIMESTAMP(v.shipping_date_dateorders, 'MM/DD/YYYY HH24:MI'),
    clean_text(v.order_status),
    clean_text(v.type),
    clean_text(v.shipping_mode),
    clean_text(v.delivery_status),
    v.days_for_shipment_scheduled::INT,
    v.late_delivery_risk::INT,
    l.location_id
FROM staging.ventas v
JOIN location l ON 
    l.city IS NOT DISTINCT FROM clean_text(v.order_city) AND
    l.state IS NOT DISTINCT FROM clean_text(v.order_state) AND
    l.country = CASE WHEN clean_text(v.order_country) = 'EE. UU.' THEN 'Estados Unidos' 
                     ELSE clean_text(v.order_country) END;

-- 8. ORDER_ITEM
INSERT INTO order_item (
    order_item_id, order_id, product_id, quantity, unit_price, discount, profit
)
SELECT 
    order_item_id::INT,
    order_id::INT,
    product_card_id::INT,
    order_item_quantity::INT,
    order_item_product_price::NUMERIC(10,2),
    order_item_discount::NUMERIC(10,2),
    order_profit_per_order::NUMERIC(12,2)
FROM staging.ventas;

-- 9. WEB_VISIT (Cruce por nombre normalizado y detección de add_to_cart, Regla L02 y L04)
INSERT INTO web_visit (product_id, visit_timestamp, ip_address, event_type)
SELECT 
    p.product_id,
    TO_TIMESTAMP(v.date, 'MM/DD/YYYY HH24:MI'),
    v.ip::INET,
    CASE WHEN v.url LIKE '%/add_to_cart' THEN 'add_to_cart' ELSE 'view' END
FROM staging.visitas v
JOIN product p ON LOWER(p.product_name) = LOWER(clean_text(v.product));
