-- OLTP schema in third normal form (3NF). Run on database dataco, schema public.
-- Names are in English. Constraints are part of the DDL, so the load itself
-- proves that the data respects them.

-- Text cleaning: collapses spaces and turns empty strings into NULL




CREATE FUNCTION clean_text(t TEXT) RETURNS TEXT
LANGUAGE sql IMMUTABLE AS
$$ SELECT NULLIF(TRIM(REGEXP_REPLACE(t, '\s+', ' ', 'g')), '') $$;

-- Keeps updated_at current on every UPDATE (DEFAULT NOW() only covers INSERT)
CREATE FUNCTION set_updated_at() RETURNS trigger
LANGUAGE plpgsql AS
$$ BEGIN NEW.updated_at := NOW(); RETURN NEW; END $$;

CREATE TABLE department (
  department_id   INT PRIMARY KEY,
  department_name TEXT NOT NULL UNIQUE,
  updated_at      TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE category (
  category_id   INT PRIMARY KEY,
  category_name TEXT NOT NULL,        -- no UNIQUE: "Electronics" exists with 2 ids
  department_id INT NOT NULL REFERENCES department,
  updated_at    TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE product (
  product_id    INT PRIMARY KEY,
  product_name  TEXT NOT NULL UNIQUE,
  catalog_price NUMERIC(10,2),        -- NULL for products inferred from web logs
  image_url     TEXT,
  category_id   INT REFERENCES category,
  source_origin TEXT NOT NULL CHECK (source_origin IN ('sales','inferred_logs')),
  updated_at    TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE region (
  region_id   SERIAL PRIMARY KEY,
  region_name TEXT NOT NULL UNIQUE,
  market      TEXT NOT NULL,
  updated_at  TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE location (
  location_id SERIAL PRIMARY KEY,
  city        TEXT,
  state       TEXT,
  country     TEXT NOT NULL,
  region_id   INT REFERENCES region,  -- optional: customer-only places have none
  updated_at  TIMESTAMP NOT NULL DEFAULT NOW(),
  UNIQUE (city, state, country)       -- homonym cities need the full triple
);

CREATE TABLE customer (
  customer_id INT PRIMARY KEY,
  first_name  TEXT,
  last_name   TEXT,                   -- empty in 8 source rows
  segment     TEXT,
  street      TEXT,
  zip_code    TEXT,                   -- empty in 3 source rows (padded to 5 digits)
  latitude    NUMERIC(9,6),
  longitude   NUMERIC(9,6),
  email       TEXT,                   -- synthetic (Faker): the source has XXXXXXXXX
  phone       TEXT,                   -- synthetic (Faker)
  location_id INT REFERENCES location,
  updated_at  TIMESTAMP NOT NULL DEFAULT NOW()
);

-- shipping_mode -> scheduled_days holds in the data (3NF), so it has its own table
CREATE TABLE shipping_mode (
  shipping_mode_id SERIAL PRIMARY KEY,
  mode_name        TEXT NOT NULL UNIQUE,
  scheduled_days   INT NOT NULL,      -- no UNIQUE: two modes may share a deadline
  updated_at       TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE orders (
  order_id                INT PRIMARY KEY,
  customer_id             INT NOT NULL REFERENCES customer,
  order_date              TIMESTAMP NOT NULL,
  shipping_date           TIMESTAMP,
  order_status            TEXT NOT NULL,
  payment_type            TEXT,
  shipping_mode_id        INT REFERENCES shipping_mode,
  delivery_status         TEXT,
  destination_location_id INT REFERENCES location,
  updated_at              TIMESTAMP NOT NULL DEFAULT NOW(),
  CONSTRAINT chk_orders_shipping_after_order
    CHECK (shipping_date IS NULL OR shipping_date >= order_date)
  -- late_delivery_risk and actual_shipping_days are derived: see vw_order_full
);

CREATE TABLE order_item (
  order_item_id INT PRIMARY KEY,
  order_id      INT NOT NULL REFERENCES orders,
  product_id    INT NOT NULL REFERENCES product,
  quantity      INT NOT NULL CHECK (quantity > 0),
  unit_price    NUMERIC(10,2),        -- price at the time of purchase
  discount      NUMERIC(10,2) NOT NULL DEFAULT 0,
  profit        NUMERIC(12,2),        -- 18.7 % are negative: kept as is
  updated_at    TIMESTAMP NOT NULL DEFAULT NOW(),
  CONSTRAINT chk_order_item_financials
    CHECK (unit_price >= 0 AND discount >= 0 AND discount <= quantity * unit_price)
);

CREATE TABLE web_visit (
  visit_id        BIGSERIAL PRIMARY KEY,
  product_id      INT NOT NULL REFERENCES product,
  visit_timestamp TIMESTAMP NOT NULL,
  ip_address      INET,
  event_type      TEXT NOT NULL DEFAULT 'view' CHECK (event_type IN ('view','add_to_cart'))
);
