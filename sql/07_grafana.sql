-- Grafana panel queries (Chapter 10). Reference file: copy each query into its panel.
-- Do NOT run the whole file with Alt+X (it uses Grafana macros such as $__timeFilter).
-- Grafana connects as grafana_user (role readonly + pg_monitor, see 06_security.sql).
-- Data covers 2015-01-01 to 2018-01-31: set the dashboard time range to that period.
-- Format: "Time series" only where the query returns a column named time; otherwise "Table".

-- ===== BUSINESS =====
-- N1 Monthly sales and profit (Time series)
SELECT date_trunc('month', order_date) AS time,
       SUM(net_sales) AS sales,
       SUM(profit)    AS profit
FROM vw_order_details_enriched
WHERE order_status NOT IN ('CANCELED','SUSPECTED_FRAUD') AND $__timeFilter(order_date)
GROUP BY 1 ORDER BY 1;

-- N2 Profitability by category (Table or Bar chart)
SELECT c.category_name AS category,
       SUM(e.net_sales) AS sales,
       SUM(e.profit)    AS profit,
       ROUND(100.0 * SUM(e.profit) / NULLIF(SUM(e.net_sales), 0), 1) AS margin_pct,
       ROUND(100.0 * COUNT(*) FILTER (WHERE e.profit < 0) / COUNT(*), 1) AS pct_items_with_loss
FROM vw_order_details_enriched e
JOIN product p  ON p.product_id = e.product_id
JOIN category c ON c.category_id = p.category_id
WHERE e.order_status NOT IN ('CANCELED','SUSPECTED_FRAUD')
GROUP BY c.category_id, c.category_name ORDER BY profit DESC LIMIT 10;

-- N3 On-time vs late orders by shipping mode (Bar chart, Stacking: Normal)
-- Late = actual calendar days > scheduled days. Canceled/fraud orders are excluded:
-- their shipping dates are not meaningful.
SELECT shipping_mode AS "Shipping mode",
       COUNT(*) FILTER (WHERE actual_shipping_days <= scheduled_shipping_days) AS "On time",
       COUNT(*) FILTER (WHERE actual_shipping_days >  scheduled_shipping_days) AS "Late"
FROM vw_order_full
WHERE shipping_date IS NOT NULL AND order_status NOT IN ('CANCELED','SUSPECTED_FRAUD')
GROUP BY shipping_mode ORDER BY 3 DESC;

-- N4 Promised vs actual days by shipping mode (Bar chart)
SELECT shipping_mode AS "Shipping mode",
       ROUND(AVG(scheduled_shipping_days), 2) AS "Promised days",
       ROUND(AVG(actual_shipping_days), 2)    AS "Actual days"
FROM vw_order_full
WHERE shipping_date IS NOT NULL AND order_status NOT IN ('CANCELED','SUSPECTED_FRAUD')
GROUP BY shipping_mode ORDER BY 3 DESC;

-- N5 Delivery status (Pie chart)
SELECT delivery_status, COUNT(*) AS orders
FROM orders GROUP BY 1 ORDER BY 2 DESC;

-- N6 Sales and profit by market (Bar chart)
SELECT COALESCE(r.market, 'No region') AS market,
       SUM(e.net_sales) AS sales, SUM(e.profit) AS profit
FROM vw_order_details_enriched e
LEFT JOIN location l ON l.location_id = e.destination_location_id
LEFT JOIN region r   ON r.region_id = l.region_id
WHERE e.order_status NOT IN ('CANCELED','SUSPECTED_FRAUD')
GROUP BY 1 ORDER BY sales DESC;

-- N7 Customer segments (Table)
SELECT c.segment,
       COUNT(DISTINCT e.customer_id) AS customers,
       COUNT(DISTINCT e.order_id)    AS orders,
       SUM(e.net_sales)              AS sales,
       ROUND(SUM(e.net_sales) / COUNT(DISTINCT e.order_id), 2) AS avg_ticket
FROM vw_order_details_enriched e
JOIN customer c ON c.customer_id = e.customer_id
WHERE e.order_status NOT IN ('CANCELED','SUSPECTED_FRAUD')
GROUP BY c.segment ORDER BY sales DESC;

-- N8 Web interest vs sales by product, Sep 2017 - Jan 2018 (Table)
WITH v AS (
  SELECT product_id,
         COUNT(*) FILTER (WHERE event_type = 'view')        AS views,
         COUNT(*) FILTER (WHERE event_type = 'add_to_cart') AS carts
  FROM vw_web_visit_deduplicated GROUP BY product_id),
s AS (
  SELECT product_id, SUM(quantity) AS units
  FROM vw_order_details_enriched
  WHERE order_date >= '2017-09-01' AND order_status NOT IN ('CANCELED','SUSPECTED_FRAUD')
  GROUP BY product_id)
SELECT p.product_name, v.views, v.carts, COALESCE(s.units, 0) AS units_sold
FROM v JOIN product p ON p.product_id = v.product_id
LEFT JOIN s ON s.product_id = v.product_id
ORDER BY v.views DESC LIMIT 10;

-- N9 Sales by payment type (Pie chart)
SELECT payment_type, COUNT(DISTINCT order_id) AS orders, SUM(net_sales) AS sales
FROM vw_order_details_enriched
WHERE order_status NOT IN ('CANCELED','SUSPECTED_FRAUD')
GROUP BY 1 ORDER BY sales DESC;

-- ===== DATABASE (DBA) =====
-- M1 Connection usage (Gauge, 0 to 100)
SELECT COUNT(*) AS connections,
       current_setting('max_connections')::int AS maximum,
       ROUND(100.0 * COUNT(*) / current_setting('max_connections')::int, 2) AS percentage
FROM pg_stat_activity;

-- M2 Database size (Stat, unit: bytes IEC)
SELECT pg_database_size(current_database()) AS bytes;

-- M3 Long-running queries (Table)
SELECT pid, usename, state, now() - query_start AS duration, LEFT(query, 80) AS query
FROM pg_stat_activity
WHERE state <> 'idle' AND now() - query_start > interval '1 minute'
ORDER BY duration DESC;

-- M4 Blocked sessions (Stat)
SELECT COUNT(*) AS blocked_sessions FROM pg_stat_activity
WHERE cardinality(pg_blocking_pids(pid)) > 0;

-- M5 Dead tuples per table (Bar chart)
SELECT relname AS table_name, n_dead_tup AS dead_tuples, n_live_tup AS live_tuples,
       ROUND(100.0 * n_dead_tup / NULLIF(n_live_tup + n_dead_tup, 0), 2) AS dead_pct
FROM pg_stat_user_tables WHERE schemaname = 'public'
ORDER BY n_dead_tup DESC LIMIT 5;

-- M6 Cache hit ratio (Gauge; good above 98 %)
SELECT ROUND(100.0 * SUM(blks_hit) / NULLIF(SUM(blks_hit) + SUM(blks_read), 0), 2)
       AS cache_hit_ratio_pct
FROM pg_stat_database WHERE datname = current_database();

-- M7 Index scans vs sequential scans per table (Table)
SELECT relname AS table_name, seq_scan, idx_scan,
       ROUND(100.0 * idx_scan / NULLIF(seq_scan + idx_scan, 0), 2) AS index_usage_pct,
       pg_size_pretty(pg_total_relation_size(relid)) AS total_size
FROM pg_stat_user_tables WHERE schemaname = 'public'
ORDER BY pg_total_relation_size(relid) DESC;
