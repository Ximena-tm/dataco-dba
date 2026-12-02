-- 1. Limpiar esquema public sin tocar staging
DROP SCHEMA IF EXISTS public CASCADE;
CREATE SCHEMA public;

-- 2. Función de limpieza de espacios (Regla A07)
CREATE OR REPLACE FUNCTION clean_text(t TEXT) RETURNS TEXT
LANGUAGE sql IMMUTABLE AS
$$ SELECT NULLIF(TRIM(REGEXP_REPLACE(t, '\s+', ' ', 'g')), '') $$;

-- 3. Creación de tablas OLTP en inglés (3FN + auditoría OLAP)
CREATE TABLE department (
    department_id INT PRIMARY KEY,
    department_name TEXT NOT NULL,
    updated_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE category (
    category_id INT PRIMARY KEY,
    category_name TEXT NOT NULL, -- Sin UNIQUE por Electronics (IDs 13 y 37, Regla A09)
    department_id INT NOT NULL REFERENCES department(department_id),
    updated_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE product (
    product_id INT PRIMARY KEY,
    product_name TEXT NOT NULL UNIQUE,
    catalog_price NUMERIC(10,2),
    image_url TEXT,
    category_id INT REFERENCES category(category_id),
    source_origin TEXT NOT NULL CHECK (source_origin IN ('sales', 'inferred_logs')),
    updated_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE region (
    region_id SERIAL PRIMARY KEY,
    region_name TEXT NOT NULL UNIQUE,
    market TEXT NOT NULL,
    updated_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE location (
    location_id SERIAL PRIMARY KEY,
    city TEXT,
    state TEXT,
    country TEXT NOT NULL,
    region_id INT REFERENCES region(region_id),
    updated_at TIMESTAMP DEFAULT NOW(),
    UNIQUE (city, state, country)
);

CREATE TABLE customer (
    customer_id INT PRIMARY KEY,
    first_name TEXT,
    last_name TEXT,
    segment TEXT,
    street TEXT,
    zip_code TEXT,
    latitude NUMERIC(9,6),
    longitude NUMERIC(9,6),
    email TEXT,
    phone TEXT,
    location_id INT REFERENCES location(location_id),
    updated_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE orders (
    order_id INT PRIMARY KEY,
    customer_id INT NOT NULL REFERENCES customer(customer_id),
    order_date TIMESTAMP NOT NULL,
    shipping_date TIMESTAMP,
    order_status TEXT NOT NULL,
    payment_type TEXT,
    shipping_mode TEXT,
    delivery_status TEXT,
    scheduled_shipping_days INT,
    late_delivery_risk INT CHECK (late_delivery_risk IN (0, 1)),
    destination_location_id INT REFERENCES location(location_id),
    updated_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE order_item (
    order_item_id INT PRIMARY KEY,
    order_id INT NOT NULL REFERENCES orders(order_id),
    product_id INT NOT NULL REFERENCES product(product_id),
    quantity INT NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(10,2),
    discount NUMERIC(10,2) DEFAULT 0,
    profit NUMERIC(12,2),
    updated_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE web_visit (
    visit_id BIGSERIAL PRIMARY KEY,
    product_id INT NOT NULL REFERENCES product(product_id),
    visit_timestamp TIMESTAMP NOT NULL,
    ip_address INET,
    event_type TEXT NOT NULL DEFAULT 'view' CHECK (event_type IN ('view', 'add_to_cart'))
);

-- 4. Índices para acelerar extracciones hacia OLAP
CREATE INDEX idx_orders_date ON orders(order_date);
CREATE INDEX idx_orders_customer ON orders(customer_id);
CREATE INDEX idx_order_item_order ON order_item(order_id);
CREATE INDEX idx_order_item_product ON order_item(product_id);
CREATE INDEX idx_web_visit_product ON web_visit(product_id);
CREATE INDEX idx_web_visit_ts ON web_visit(visit_timestamp);

