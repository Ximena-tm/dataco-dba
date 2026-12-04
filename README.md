# Administración de Base de Datos 2027-01
Base de datos OLTP DataCo (Meridiano)

Proyecto final de Administración de Base de Datos. Una base de datos PostgreSQL normalizada (3FN, nombres en inglés) construida a partir de los datos de DataCo Smart Supply Chain: 180,519 líneas de pedido, 65,752 pedidos, 20,652 clientes, 122 productos y 469,977 visitas web.
Sitio de demostración del negocio ficticio: https://ximena-tm.github.io/dataco-dba/

## Requisitos
Docker con Docker Compose, Python 3 (`venv`), Git y DBeaver.

## Datos (no están en el repositorio)
Descarga los archivos desde https://data.mendeley.com/datasets/8gx2fvg2k6/5 y colócalos en `data/`:
`DataCoSupplyChainDataset.csv` y `tokenized_access_logs.csv`.

## Configuración inicial
1. `cp .env.example .env` y completa las contraseñas.
2. `docker compose up -d`
3. `python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt`
4. `python etl/load_staging.py` (carga los archivos CSV tal como están en el esquema `staging`).

## Ejecutar los scripts, en este orden (DBeaver: abre el archivo, conexión `dataco`, `Alt+X`)
| Script | Qué hace |
|---|---|
| `sql/00_init.sql` | Crea el esquema `staging` |
| `sql/01_profiling.sql` | Revisa las dependencias funcionales (solo lectura) |
| `sql/02_ddl.sql` | Crea las 10 tablas, restricciones y funciones auxiliares |
| `sql/03_load.sql` | Limpia y carga las tablas desde `staging` (verifica primero sus propios supuestos) |
| `sql/04_indexes_views.sql` | Índices, disparadores (`triggers`) de `updated_at` y vistas |
| `python etl/faker_contacts.py` | Correo electrónico y teléfono sintéticos para cada cliente (semilla fija) |
| `sql/05_verification.sql` | Conteos, registros huérfanos, reconstrucción contra `staging`, calidad de datos |
| `sql/06_security.sql` | Roles `readonly` / `readwrite` y usuarios (configura las contraseñas después) |
| `sql/07_grafana.sql` | Consultas de los paneles de Grafana (archivo de referencia) |

Los resultados esperados están escritos junto a cada bloque de `05_verification.sql`.

## Modelo
Fuente del diagrama: `docs/er_oltp.mmd` (Mermaid). Tablas: `department`, `category`, `product`, `region`, `location`, `customer`, `shipping_mode`, `orders`, `order_item`, `web_visit`.
Vistas: `vw_order_full`, `vw_order_details_enriched`, `vw_customer_directory`, `vw_web_visit_deduplicated`.

## Decisiones de datos
- Se conservan las visitas web repetidas exactas (3,249); la vista las elimina.
- Cuatro productos que aparecen únicamente en los registros web se cargan como productos nuevos (`inferred_logs`).
- Los estados de EE. UU. se almacenan con su nombre completo en inglés; los nombres de países conservan el idioma de origen.
- El correo electrónico y el teléfono son sintéticos (en el origen están enmascarados).
- `late_delivery_risk` y los días reales de envío son calculados/derivados (ver `vw_order_full`).

## Repositorio
`main` contiene el sitio publicado y la versión liberada; `develop` integra los cambios; el trabajo se realiza en ramas `feature/*`.