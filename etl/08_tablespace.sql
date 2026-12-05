-- Ver ubicación y tamaño ANTES 
SELECT c.relname AS table_name,
       COALESCE(t.spcname, 'pg_default') AS tablespace,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size
FROM pg_class c
JOIN pg_namespace n ON c.relnamespace = n.oid
LEFT JOIN pg_tablespace t ON c.reltablespace = t.oid
WHERE c.relkind = 'r' AND n.nspname = 'public'
ORDER BY pg_total_relation_size(c.oid) DESC
LIMIT 5;

-- Crear tablespace y mover order_item + su índice principal
CREATE TABLESPACE ts_sales LOCATION '/var/lib/postgresql/tablespaces/ts_sales';
ALTER TABLE public.order_item SET TABLESPACE ts_sales;
ALTER INDEX public.idx_order_item_order SET TABLESPACE ts_sales;

-- Mantenimiento y edad de transacciones
VACUUM ANALYZE public.order_item;
SELECT datname, age(datfrozenxid) AS xid_age FROM pg_database WHERE datname = current_database();