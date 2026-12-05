import csv
import time
import boto3
from boto3.dynamodb.conditions import Key

dynamodb = boto3.resource(
    "dynamodb",
    endpoint_url="http://127.0.0.1:8000",
    region_name="us-east-1",
    aws_access_key_id="local",
    aws_secret_access_key="local",
)

TABLE_NAME = "WebVisits"

# 1. Recrear tabla si ya existe
existing = [t.name for t in dynamodb.tables.all()]
if TABLE_NAME in existing:
    dynamodb.Table(TABLE_NAME).delete()
    dynamodb.Table(TABLE_NAME).wait_until_not_exists()

print(f"Creando tabla {TABLE_NAME}...")
table = dynamodb.create_table(
    TableName=TABLE_NAME,
    KeySchema=[
        {"AttributeName": "product_id", "KeyType": "HASH"},
        {"AttributeName": "visit_ts_id", "KeyType": "RANGE"},
    ],
    AttributeDefinitions=[
        {"AttributeName": "product_id", "AttributeType": "N"},
        {"AttributeName": "visit_ts_id", "AttributeType": "S"},
        {"AttributeName": "event_type", "AttributeType": "S"},
    ],
    GlobalSecondaryIndexes=[
        {
            "IndexName": "EventTypeIndex",
            "KeySchema": [
                {"AttributeName": "event_type", "KeyType": "HASH"},
                {"AttributeName": "visit_ts_id", "KeyType": "RANGE"},
            ],
            "Projection": {"ProjectionType": "ALL"},
            "ProvisionedThroughput": {"ReadCapacityUnits": 5, "WriteCapacityUnits": 5},
        }
    ],
    ProvisionedThroughput={"ReadCapacityUnits": 5, "WriteCapacityUnits": 5},
)
table.wait_until_exists()

# 2. Carga masiva con batch_writer
t0 = time.time()
sample_product_id = None
count = 0

with open("web_visits.csv", newline="", encoding="utf-8") as f:
    reader = csv.DictReader(f)
    with table.batch_writer() as batch:
        for row in reader:
            pid = int(row["product_id"])
            if sample_product_id is None:
                sample_product_id = pid
            batch.put_item(
                Item={
                    "product_id": pid,
                    "visit_ts_id": f"{row['ts']}#{row['visit_id']}",
                    "visit_id": int(row["visit_id"]),
                    "timestamp": row["ts"],
                    "ip_address": row["ip"] or "unknown",
                    "event_type": row["event_type"],
                }
            )
            count += 1

print(f"Cargados {count:,} registros en {time.time() - t0:.2f}s.\n")

# 3. Consulta 1: Últimas 5 visitas de un producto específico (por PK + SK)
t1 = time.time()
resp1 = table.query(
    KeyConditionExpression=Key("product_id").eq(sample_product_id),
    ScanIndexForward=False,
    Limit=5,
)
print(f"[Query 1] Últimas 5 visitas del producto {sample_product_id} ({(time.time()-t1)*1000:.1f} ms):")
for item in resp1["Items"]:
    print(f"  - {item['timestamp']} | {item['event_type']:11s} | IP: {item['ip_address']}")

# 4. Consulta 2: Conteo de eventos 'add_to_cart' usando el GSI
t2 = time.time()
resp2 = table.query(
    IndexName="EventTypeIndex",
    KeyConditionExpression=Key("event_type").eq("add_to_cart"),
    Select="COUNT",
)
print(f"\n[Query 2] Total eventos 'add_to_cart' en GSI: {resp2['Count']:,} ({(time.time()-t2)*1000:.1f} ms)")

# 5. Consulta 3: Últimos 5 eventos 'add_to_cart' en la plataforma
t3 = time.time()
resp3 = table.query(
    IndexName="EventTypeIndex",
    KeyConditionExpression=Key("event_type").eq("add_to_cart"),
    ScanIndexForward=False,
    Limit=5,
)
print(f"\n[Query 3] Últimos 5 'add_to_cart' ({(time.time()-t3)*1000:.1f} ms):")
for item in resp3["Items"]:
    print(f"  - Producto {item['product_id']} | {item['timestamp']} | IP: {item['ip_address']}")
