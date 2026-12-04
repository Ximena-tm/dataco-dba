-- Profiling of staging.ventas: functional dependencies (0 violations = it holds).
-- Row counts
SELECT 'ventas' AS table_name, count(*) AS row_count FROM staging.ventas
UNION ALL SELECT 'visitas', count(*) FROM staging.visitas;

SELECT 'order_id -> type' AS dependency, count(*) AS violations FROM (
  SELECT order_id FROM staging.ventas GROUP BY order_id HAVING count(DISTINCT type) > 1) t
UNION ALL SELECT 'order_id -> delivery_status', count(*) FROM (
  SELECT order_id FROM staging.ventas GROUP BY order_id HAVING count(DISTINCT delivery_status) > 1) t
UNION ALL SELECT 'order_id -> days_for_shipping_real', count(*) FROM (
  SELECT order_id FROM staging.ventas GROUP BY order_id HAVING count(DISTINCT days_for_shipping_real) > 1) t
UNION ALL SELECT 'order_id -> late_delivery_risk', count(*) FROM (
  SELECT order_id FROM staging.ventas GROUP BY order_id HAVING count(DISTINCT late_delivery_risk) > 1) t
UNION ALL SELECT 'shipping_mode -> days_for_shipment_scheduled', count(*) FROM (
  SELECT shipping_mode FROM staging.ventas GROUP BY 1 HAVING count(DISTINCT days_for_shipment_scheduled) > 1) t
UNION ALL SELECT '(order_state, order_country) -> order_region', count(*) FROM (
  SELECT order_state, order_country FROM staging.ventas GROUP BY 1,2 HAVING count(DISTINCT order_region) > 1) t
UNION ALL SELECT 'order_region -> market', count(*) FROM (
  SELECT order_region FROM staging.ventas GROUP BY 1 HAVING count(DISTINCT market) > 1) t
UNION ALL SELECT 'order_country -> order_region (must fail)', count(*) FROM (
  SELECT order_country FROM staging.ventas GROUP BY 1 HAVING count(DISTINCT order_region) > 1) t;
