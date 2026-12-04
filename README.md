# dataco-dba
Administracion de Base de Datos 2027-01
# DataCo OLTP database (Meridiano)

Final project for Database Administration. A normalized PostgreSQL database (3NF,
English names) built from the DataCo Smart Supply Chain data: 180,519 order lines,
65,752 orders, 20,652 customers, 122 products and 469,977 web visits.
Demo site of the fictional business: https://ximena-tm.github.io/dataco-dba/

## Requirements
Docker with Docker Compose, Python 3 (venv), Git and DBeaver.

## Data (not in the repository)
Download the files from https://data.mendeley.com/datasets/8gx2fvg2k6/5 and put them in `data/`:
`DataCoSupplyChainDataset.csv` and `tokenized_access_logs.csv`.

## Setup
1. `cp .env.example .env` and fill in the passwords.
2. `docker compose up -d`
3. `python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt`
4. `python etl/load_staging.py` (loads the CSV files as they are into schema `staging`).

## Run the scripts, in this order (DBeaver: open the file, connection `dataco`, Alt+X)
| Script | What it does |
|---|---|
| `sql/00_init.sql` | Creates schema `staging` |
| `sql/01_profiling.sql` | Checks the functional dependencies (read-only) |
| `sql/02_ddl.sql` | Creates the 10 tables, constraints and helper functions |
| `sql/03_load.sql` | Cleans and loads the tables from `staging` (checks its own assumptions first) |
| `sql/04_indexes_views.sql` | Indexes, `updated_at` triggers and views |
| `python etl/faker_contacts.py` | Synthetic email and phone for every customer (fixed seed) |
| `sql/05_verification.sql` | Counts, orphans, rebuild against staging, data quality |
| `sql/06_security.sql` | Roles `readonly` / `readwrite` and users (set passwords afterwards) |
| `sql/07_grafana.sql` | Queries of the Grafana panels (reference file) |

Expected results are written next to each block of `05_verification.sql`.

## Model
Diagram source: `docs/er_oltp.mmd` (Mermaid). Tables: department, category, product, region,
location, customer, shipping_mode, orders, order_item, web_visit.
Views: `vw_order_full`, `vw_order_details_enriched`, `vw_customer_directory`,
`vw_web_visit_deduplicated`.

## Data decisions
- Exact repeated web visits (3,249) are kept; the view removes them.
- Four products that appear only in the web logs are loaded as new products (`inferred_logs`).
- US states are stored with their English full name; country names keep the source language.
- Email and phone are synthetic (the source has them masked).
- `late_delivery_risk` and actual shipping days are derived (see `vw_order_full`).

## Repository
`main` holds the published site and the released version; `develop` integrates;
work is done in `feature/*` branches.
