"""Loads the two CSV files as they are into the staging schema (nothing is cleaned).

Run from the repository root with the virtual environment active and Docker up:
    python etl/load_staging.py
Only the column names are standardized (lowercase, underscores).
"""
import os
import re
import pandas as pd
from dotenv import load_dotenv
from sqlalchemy import create_engine
from sqlalchemy.engine import URL

load_dotenv()
url = URL.create(
    "postgresql+psycopg2",
    username=os.environ["POSTGRES_USER"],
    password=os.environ["POSTGRES_PASSWORD"],
    host=os.getenv("DB_HOST", "localhost"),
    port=int(os.getenv("DB_PORT", "6543")),
    database=os.environ["POSTGRES_DB"],
)
engine = create_engine(url)


def clean_name(name):
    return re.sub(r"\W+", "_", name.strip().lower()).strip("_")


def load(path, table, **options):
    df = pd.read_csv(path, **options)
    df.columns = [clean_name(c) for c in df.columns]
    df.to_sql(table, engine, schema="staging", index=False,
              if_exists="replace", chunksize=2000, method="multi")
    print(f"{table}: {len(df)} rows loaded")


# table names stay ventas / visitas: all scripts read staging.ventas and staging.visitas
load("data/DataCoSupplyChainDataset.csv", "ventas", encoding="latin-1")
load("data/tokenized_access_logs.csv", "visitas")
