"""Generates SYNTHETIC email and phone values for every customer.

The source has the email masked (XXXXXXXXX) and no phone.
A fixed seed makes the load repeatable: the result is always the same.
Emails use reserved domains (example.com/.org/.net): they are not real addresses.
Run after 03_load.sql, with the Docker database up.
"""
import os
from dotenv import load_dotenv
from faker import Faker
from sqlalchemy import create_engine, text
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

Faker.seed(2026)
fake = Faker("es_MX")
domains = ["example.com", "example.org", "example.net"]

with engine.begin() as con:
    ids = [r[0] for r in con.execute(
        text("SELECT customer_id FROM customer ORDER BY customer_id"))]
    rows = [
        {
            "id": i,
            "email": f"{fake.user_name()}{i}@{fake.random_element(domains)}",
            "phone": fake.phone_number(),
        }
        for i in ids
    ]
    con.execute(
        text("UPDATE customer SET email = :email, phone = :phone WHERE customer_id = :id"),
        rows,
    )
print(f"customers updated: {len(rows)}")
