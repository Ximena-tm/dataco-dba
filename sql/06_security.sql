-- Least-privilege security. Run as the master user. Safe to run again.
-- Passwords are NOT in this file: set them afterwards, for example
--   ALTER USER grafana_user PASSWORD '...';

-- Step 1. Remove what PUBLIC gets by default
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON DATABASE dataco FROM PUBLIC;

-- Step 2. Roles by purpose (no LOGIN)
DO $$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'readonly') THEN
    CREATE ROLE readonly NOLOGIN; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'readwrite') THEN
    CREATE ROLE readwrite NOLOGIN; END IF;
END $$;

-- readonly: queries only
GRANT CONNECT ON DATABASE dataco TO readonly;
GRANT USAGE ON SCHEMA public TO readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO readonly;
GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO readonly;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO readonly;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON SEQUENCES TO readonly;

-- readwrite: queries and changes data (cannot create or drop objects)
GRANT CONNECT ON DATABASE dataco TO readwrite;
GRANT USAGE ON SCHEMA public TO readwrite;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO readwrite;
GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA public TO readwrite;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO readwrite;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO readwrite;

-- Personal data: readonly cannot read street, coordinates, email or phone from the
-- customer table. It uses vw_customer_directory, which does not include them.
REVOKE SELECT ON customer FROM readonly;
GRANT SELECT (customer_id, first_name, last_name, segment, zip_code, location_id)
  ON customer TO readonly;

-- Step 3. Login users (no password here)
DO $$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'reporting_user1') THEN
    CREATE USER reporting_user1; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_user1') THEN
    CREATE USER app_user1; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'grafana_user') THEN
    CREATE USER grafana_user; END IF;
END $$;
GRANT readonly  TO reporting_user1;
GRANT readwrite TO app_user1;
GRANT readonly  TO grafana_user;
GRANT pg_monitor TO grafana_user;   -- lets Grafana read pg_stat_* for the DBA panels

-- Step 4. Check the roles
SELECT r.rolname AS user_name,
       COALESCE(string_agg(g.rolname, ', ' ORDER BY g.rolname), '(no roles)') AS roles
FROM pg_roles r
LEFT JOIN pg_auth_members m ON m.member = r.oid
LEFT JOIN pg_roles g ON g.oid = m.roleid
WHERE r.rolname IN ('reporting_user1', 'app_user1', 'grafana_user')
GROUP BY r.rolname;
