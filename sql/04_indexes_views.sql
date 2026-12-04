-- Indexes, updated_at triggers and views. Run after 03_load.sql.

-- Indexes on foreign keys (PostgreSQL only indexes primary keys by itself) and dates
CREATE INDEX idx_category_department  ON category(department_id);
CREATE INDEX idx_product_category     ON product(category_id);
CREATE INDEX idx_location_region      ON location(region_id);
CREATE INDEX idx_customer_location    ON customer(location_id);
CREATE INDEX idx_orders_customer      ON orders(customer_id);
CREATE INDEX idx_orders_destination   ON orders(destination_location_id);
CREATE INDEX idx_orders_shipping_mode ON orders(shipping_mode_id);
CREATE INDEX idx_orders_order_date    ON orders(order_date);
CREATE INDEX idx_order_item_order     ON order_item(order_id);
CREATE INDEX idx_order_item_product   ON order_item(product_id);
CREATE INDEX idx_web_visit_product    ON web_visit(product_id);
CREATE INDEX idx_web_visit_timestamp  ON web_visit(visit_timestamp);

-- updated_at is refreshed on every UPDATE
DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['department','category','product','region','location',
                           'customer','shipping_mode','orders','order_item']
  LOOP
    EXECUTE format('CREATE TRIGGER trg_%I_updated_at BEFORE UPDATE ON %I
                    FOR EACH ROW EXECUTE FUNCTION set_updated_at()', t, t);
  END LOOP;
END $$;

-- Orders with the derived columns: scheduled days, late-delivery flag, actual days
CREATE VIEW vw_order_full AS
SELECT o.order_id, o.customer_id, o.order_date, o.shipping_date, o.order_status,
       o.payment_type, sm.mode_name AS shipping_mode, o.delivery_status,
       sm.scheduled_days AS scheduled_shipping_days,
       CASE WHEN o.delivery_status = 'Late delivery' THEN 1 ELSE 0 END AS late_delivery_risk,
       (o.shipping_date::date - o.order_date::date) AS actual_shipping_days,
       o.destination_location_id
FROM orders o
LEFT JOIN shipping_mode sm ON sm.shipping_mode_id = o.shipping_mode_id;

-- Order lines with calculated metrics (bridge for a future analytical model)
CREATE VIEW vw_order_details_enriched AS
SELECT oi.order_item_id, f.order_id, f.customer_id, oi.product_id,
       f.order_date, f.shipping_date, f.order_status, f.payment_type, f.shipping_mode,
       f.delivery_status, f.destination_location_id,
       oi.quantity, oi.unit_price, oi.discount AS discount_amount,
       (oi.quantity * oi.unit_price)                  AS gross_sales,
       (oi.quantity * oi.unit_price) - oi.discount    AS net_sales,
       oi.profit,
       f.scheduled_shipping_days, f.actual_shipping_days, f.late_delivery_risk
FROM order_item oi
JOIN vw_order_full f ON f.order_id = oi.order_id;

-- Customers without personal data: no street, coordinates, email or phone
CREATE VIEW vw_customer_directory AS
SELECT c.customer_id, c.first_name, c.last_name, c.segment, c.zip_code,
       l.city, l.state, l.country, r.region_name AS region, r.market
FROM customer c
LEFT JOIN location l ON l.location_id = c.location_id
LEFT JOIN region r   ON r.region_id = l.region_id;

-- Web visits without exact repeats (same IP, product, minute and event)
CREATE VIEW vw_web_visit_deduplicated AS
SELECT DISTINCT ON (product_id, visit_timestamp, ip_address, event_type) *
FROM web_visit
ORDER BY product_id, visit_timestamp, ip_address, event_type, visit_id;
