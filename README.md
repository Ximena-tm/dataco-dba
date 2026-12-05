# Administración de Base de Datos 2027-01 — DataCo DBA (Meridiano)

Proyecto final de la asignatura **Administración de Base de Datos**: una base de datos PostgreSQL normalizada (3FN) construida a partir de los datos de *DataCo Smart Supply Chain*. El repositorio integra modelado relacional normalizado, monitoreo operativo, análisis en grafos, almacenamiento NoSQL clave-valor y procesamiento analítico en PySpark hacia un *Lakehouse* en Parquet sobre el ecosistema DataCo.

- **Datos del negocio:** 180,519 líneas de pedido, 65,752 pedidos, 20,652 clientes, 122 productos y 469,977 visitas web.
- **Sitio de demostración del negocio ficticio:** [https://ximena-tm.github.io/dataco-dba/](https://ximena-tm.github.io/dataco-dba/)
- **Sitio de la presentacion en clase:** https://canva.link/v5pno36biqak756

---

## Descripción del Proyecto

La base de datos OLTP **DataCo (Meridiano)** es el entregable final del curso: un esquema relacional normalizado en 3FN/BCNF, con nombres en inglés, cargado desde los archivos públicos de *DataCo Smart Supply Chain* y acompañado de *tablespaces* dedicados (`ts_sales`), índices, vistas, roles de seguridad, respaldos automatizados (`pg_dump` + WAL) y consultas para dashboards de monitoreo.

### Diagrama ER

El diagrama entidad-relación completo se encuentra en `docs/diagramas/er_oltp.mmd` (Mermaid).

### Temas principales

- Arquitectura de Sistemas Gestores de Bases de Datos y redes aisladas en contenedores (`meridiano-net`).
- Modelado relacional normalizado (3FN / BCNF) y verificación de dependencias funcionales.
- Administración de almacenamiento (*tablespaces*), usuarios, roles y privilegios (`readonly` / `readwrite`).
- Optimización de consultas e índices (`EXPLAIN (ANALYZE, BUFFERS)`).
- Monitoreo del rendimiento del sistema con Grafana y métricas reales de PostgreSQL, además de respaldo físico/lógico con `databasus`.
- Integración con bases de datos orientadas a grafos (Neo4j), NoSQL clave-valor (DynamoDB) y pipelines ETL en PySpark hacia Parquet.

---

## Entorno de Desarrollo

El proyecto utiliza **Docker Compose** sobre la red *bridge* aislada **`meridiano-net`** para desplegar automáticamente todos los servicios necesarios. Dentro de `meridiano-net`, los contenedores se comunican por nombre de servicio y puerto interno nativo, mientras exponen puertos locales hacia el host (`127.0.0.1`).

| Servicio | Motor / Imagen | Puerto Interno | Puerto Local (Host) | Propósito |
| :--- | :--- | :---: | :---: | :--- |
| `db` | `postgres:16` | `5432` | `6543` | Base transaccional normalizada (3FN / BCNF) y *tablespace* `ts_sales` |
| `grafana` | `grafana/grafana` | `3000` | `3000` | Dashboards de negocio y salud del gestor (*Meridiano - DBA Health*) |
| `neo4j` | `neo4j:5` | `7474` / `7687` | `7474` / `7687` | Base orientada a grafos para análisis de co-compra y relaciones |
| `dynamodb` | `amazon/dynamodb-local` | `8000` | `8000` | Almacenamiento NoSQL para eventos de navegación (`web_visit`) |
| `dynamodb-admin` | `aaronshaf/dynamodb-admin` | `8001` | `8001` | Interfaz web conectada internamente a `http://dynamodb:8000` en `meridiano-net` |
| `jupyter` | `quay.io/jupyter/pyspark-notebook` | `8888` / `4040` | `8888` / `4040` | JupyterLab y Spark UI para ejecución de ETLs y consulta del *Lakehouse* |

> **Respaldos (`databasus`):** La estrategia de respaldo continuo (`pg_dump` + archivado WAL) se gestiona mediante la herramienta externa de respaldo DBA (`databasus`) conectada al servicio `db`.

---

## Estructura del Repositorio

```text
.
├── data/                        # CSV de origen (no versionados)
│   ├── DataCoSupplyChainDataset.csv
│   └── tokenized_access_logs.csv
│
├── sql/
│   ├── 00_init.sql              # Crea el esquema staging
│   ├── 01_profiling.sql         # Dependencias funcionales (solo lectura)
│   ├── 02_ddl.sql               # 10 tablas, restricciones y funciones auxiliares
│   ├── 03_load.sql              # Limpieza y carga desde staging
│   ├── 04_indexes_views.sql     # Índices, triggers de updated_at y vistas
│   ├── 05_verification.sql      # Conteos, huérfanos, calidad de datos
│   ├── 06_security.sql          # Roles readonly / readwrite y usuarios
│   └── 07_grafana.sql           # Consultas de los paneles de Grafana
│
├── etl/
│   ├── load_staging.py          # Carga los CSV tal como están en staging
│   ├── faker_contacts.py        # Correo y teléfono sintéticos por cliente
│   ├── 08_tablespace.sql        # Configuración del tablespace ts_sales
│   └── <pipeline>/              # Módulo ETL en POO, run.py y parameters.json
│
├── notebooks/
│   └── exploracion_lakehouse.ipynb # Lectura y validación de tablas Parquet
│
├── lakehouse/                   # Salidas analíticas Parquet + Snappy (ignorado en Git)
├── neo4j_import/                # Archivos de importación para Neo4j
├── grafana/
│   ├── provisioning/            # Datasource PostgreSQL y proveedor de dashboards
│   └── dashboards/              # Dashboards JSON (DBA Health y Negocio)
├── docs/
│   └── diagramas/
│       └── er_oltp.mmd          # Diagrama entidad-relación (Mermaid)
│
├── load_dynamodb.py             # Carga de WebVisits en DynamoDB
├── docker-compose.yml           # Definición de todos los servicios
├── .env.example                 # Plantilla de variables de entorno
└── README.md
```

---

## Requisitos Previos

Antes de iniciar, instala las siguientes herramientas:

- Docker con Docker Compose.
- Python 3 con entorno virtual (`venv`).
- Git.
- DBeaver.

---

## Configuración del Proyecto

### 1. Clonar el repositorio y preparar los datos

Los archivos de datos no están en el repositorio. Descárgalos desde [Mendeley Data](https://data.mendeley.com/datasets/8gx2fvg2k6/5) y colócalos en `data/`:

- `DataCoSupplyChainDataset.csv`
- `tokenized_access_logs.csv`

Clona el repositorio del proyecto:

```bash
git clone https://github.com/ximena-tm/dataco-dba.git
cd dataco-dba
```

*(El sitio publicado de demostración del negocio se encuentra en: [https://ximena-tm.github.io/dataco-dba/](https://ximena-tm.github.io/dataco-dba/))*

### 2. Configurar el archivo `.env`

Copia la plantilla y completa las variables del entorno local:

```bash
cp .env.example .env
```

El archivo `.env` del entorno escolar utiliza las siguientes variables y credenciales:

```env
POSTGRES_DB=dataco
POSTGRES_USER=dba_user
POSTGRES_PASSWORD=dba20271
NEO4J_USER=neo4j
NEO4J_PASSWORD=dba20271
GRAFANA_PASSWORD=dba20271
GRAFANA_DB_PASSWORD=dba20271
JUPYTER_TOKEN=meridiano123
```

> **Nota:** `docker-compose.yml` inyecta automáticamente `ETL_DB_USER` y `ETL_DB_PASSWORD` dentro del contenedor `jupyter` a partir de `POSTGRES_USER` y `POSTGRES_PASSWORD`.

### 3. Iniciar el entorno

```bash
mkdir -p notebooks lakehouse neo4j_import
docker compose up -d
docker compose ps   # Verificar que los servicios estén activos en meridiano-net
```

### 4. Entorno virtual y carga inicial

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python etl/load_staging.py   # Carga los archivos CSV tal como están en el esquema staging
```

---

## Ejecución de los Scripts

Ejecutar los scripts en este orden (DBeaver: abre el archivo, conexión `dataco` en `localhost:6543`, `Alt+X`):

| Script | Qué hace |
| :--- | :--- |
| `sql/00_init.sql` | Crea el esquema `staging` |
| `sql/01_profiling.sql` | Revisa las dependencias funcionales (solo lectura) |
| `sql/02_ddl.sql` | Crea las 10 tablas, restricciones y funciones auxiliares |
| `sql/03_load.sql` | Limpia y carga las tablas desde `staging` (verifica primero sus propios supuestos) |
| `sql/04_indexes_views.sql` | Índices, disparadores (*triggers*) de `updated_at` y vistas |
| `python etl/faker_contacts.py` | Correo electrónico y teléfono sintéticos para cada cliente (semilla fija) |
| `sql/05_verification.sql` | Conteos, registros huérfanos, reconstrucción contra `staging`, calidad de datos |
| `sql/06_security.sql` | Roles `readonly` / `readwrite` y usuarios (configura las contraseñas después) |
| `sql/07_grafana.sql` | Consultas de los paneles de Grafana (archivo de referencia) |
| `etl/08_tablespace.sql` | Administración del *tablespace* `ts_sales` (`order_item` y su índice) |

> **Nota:** Los resultados esperados están escritos junto a cada bloque de `05_verification.sql`.
>
> **Contraseña de `grafana_user`:** después de ejecutar `sql/06_security.sql`, asigna en PostgreSQL la misma contraseña configurada en `GRAFANA_DB_PASSWORD` para que Grafana se conecte automáticamente mediante el aprovisionamiento (`db:5432`, base `dataco`, `sslmode=disable`):
>
> ```sql
> ALTER USER grafana_user PASSWORD 'dba20271';
> ```
>
> Acceso a Grafana ([http://localhost:3000](http://localhost:3000)): usuario `admin` y contraseña `GRAFANA_PASSWORD` (`dba20271`). Los dashboards **Meridiano - DBA Health** y **Meridiano - Negocio** se cargan automáticamente en la carpeta **Meridiano**.
>
> **Preparación para `etl/08_tablespace.sql`:** antes de crear `ts_sales`, crea el directorio dentro del contenedor `db` con propietario `postgres`:
>
> ```bash
> docker exec -u root db bash -c "mkdir -p /var/lib/postgresql/tablespaces/ts_sales && chown postgres:postgres /var/lib/postgresql/tablespaces/ts_sales"
> ```

---

## Servicios Disponibles

Una vez iniciado el entorno podrás acceder a:

| Servicio | URL |
| :--- | :--- |
| **Grafana (Meridiano - DBA Health y Negocio)** | [http://localhost:3000](http://localhost:3000) |
| **Neo4j Browser** | [http://localhost:7474](http://localhost:7474) |
| **DynamoDB Local (API)** | [http://localhost:8000](http://localhost:8000) |
| **DynamoDB Admin (Visor Web)** | [http://localhost:8001](http://localhost:8001) |
| **JupyterLab (PySpark)** | [http://localhost:8888](http://localhost:8888) |
| **Apache Spark UI** | [http://localhost:4040](http://localhost:4040) |

---

## Modelo

- **Fuente del diagrama:** `docs/diagramas/er_oltp.mmd` (Mermaid).
- **Tablas:** `department`, `category`, `product`, `region`, `location`, `customer`, `shipping_mode`, `orders`, `order_item`, `web_visit`.
- **Tablespaces:** `ts_sales` dedicado al almacenamiento de `order_item` y su índice `idx_order_item_order`.
- **Vistas:** `vw_order_full`, `vw_order_details_enriched`, `vw_customer_directory`, `vw_web_visit_deduplicated`.

---

## Decisiones de Datos

- Se conservan las visitas web repetidas exactas (3,249); la vista las elimina.
- Cuatro productos que aparecen únicamente en los registros web se cargan como productos nuevos (`inferred_logs`).
- Los estados de EE. UU. se almacenan con su nombre completo en inglés; los nombres de países conservan el idioma de origen.
- El correo electrónico y el teléfono son sintéticos (en el origen están enmascarados).
- `late_delivery_risk` y los días reales de envío son calculados/derivados (ver `vw_order_full`).

---

## Componentes Validados

### 1. PostgreSQL y Grafana (`http://localhost:3000`)
- Esquema relacional normalizado en 3FN/BCNF (`customer`, `category`, `product`, `orders`, `order_item`, `web_visit`, entre otras).
- Optimización de consultas por rango de fecha con `idx_orders_order_date` (`0.383 ms` y `46` buffers leídos).
- Dashboard **Meridiano - DBA Health** con 7 paneles operativos (M1 a M7) conectados a métricas reales de PostgreSQL, junto con el tablero **Meridiano Negocio**.

### 2. Neo4j — Análisis en Grafos (`http://localhost:7474`)
- Entidades y relaciones cargadas desde PostgreSQL (excluyendo órdenes `CANCELED` y `SUSPECTED_FRAUD`):
  - **Nodos:** 62,897 `Order`, 20,652 `Customer`, 122 `Product`, 51 `Category`.
  - **Relaciones:** 152,903 `CONTAINS`, 62,897 `PLACED`, 121 `IN_CATEGORY`.
- **Hallazgos principales:**
  - **Co-compra (Market Basket):** El par más frecuente es *Perfect Fitness Perfect Rip Deck* + *Nike Men's CJ Elite 2 TD Football Cleat* (5,924 órdenes compartidas, consulta resuelta en 599 ms).
  - **Rentabilidad por categoría:** *Fishing* lidera en ganancia total ($641,323.24 en 14,527 ítems), seguido de *Cleats* ($405,363.80 en 19,542 ítems) y *Camping & Hiking* ($360,839.62 en 11,787 ítems).

### 3. DynamoDB Local — Eventos Web (`http://localhost:8000` y `8001`)
- Tabla `WebVisits` cargada mediante `load_dynamodb.py` (10,000 eventos recientes de `web_visit` en 26.80 s).
- **Diseño de llaves e índices:**
  - **Partition Key (PK):** `product_id` (Number)
  - **Sort Key (SK):** `visit_ts_id` (String, `YYYY-MM-DDTHH:MM:SS#visit_id`)
  - **Global Secondary Index (`EventTypeIndex`):** `event_type` (PK) + `visit_ts_id` (SK)
- **Rendimiento validado sin Scan:**
  - Consulta por producto (PK + SK descendente): `90.3 ms`.
  - Conteo de eventos `add_to_cart` en GSI (2,829 registros): `37.8 ms`.
  - Últimos 5 eventos `add_to_cart` en GSI: `4.4 ms`.

### 4. PySpark y Lakehouse Analítico (`http://localhost:8888` y `4040`)
- Cinco pipelines modulares en POO orquestados mediante `etl/<pipeline>/run.py` y `parameters.json`, conectando vía JDBC (`jdbc:postgresql://db:5432/dataco`, driver `org.postgresql:postgresql:42.7.3`) y escribiendo en formato **Parquet** con compresión **Snappy** y modo `overwrite`:
  - `ventas_por_mes` (particionado por `anio`)
  - `ventas_por_producto` (particionado por `category_id`)
  - `cliente_valor` (segmentación RFM al `2018-02-01` con umbrales `180` días, gasto `2500`, `5` pedidos; particionado por `segmento_valor`)
  - `ventas_region_categoria`
  - `estado_pedidos_diario`
- Validación de esquemas y conteos desde `notebooks/exploracion_lakehouse.ipynb`.

---

## Ejecución de la Carga a DynamoDB y ETLs PySpark

### Carga e inspección en DynamoDB

```bash
source .venv/bin/activate
python load_dynamodb.py
```

El servicio `dynamodb-admin` incluido en `docker-compose.yml` conecta internamente con `http://dynamodb:8000` dentro de `meridiano-net` y expone la interfaz web de consulta en [http://localhost:8001](http://localhost:8001).

### Ejecución de ETLs en PySpark

```bash
docker exec -it jupyter spark-submit \
  --packages org.postgresql:postgresql:42.7.3 \
  /home/jovyan/work/etl/cliente_valor/run.py /home/jovyan/work/etl/cliente_valor/parameters.json
```

---

## Repositorio

`main` contiene el sitio publicado y la versión liberada; `develop` integra los cambios; el trabajo se realiza en ramas `feature/*`.
