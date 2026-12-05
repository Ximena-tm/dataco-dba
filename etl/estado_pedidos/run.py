import importlib
import json
import sys
from pyspark.sql import SparkSession


def build_spark(cfg: dict) -> SparkSession:
    builder = (
        SparkSession.builder.appName(cfg["app_name"])
        .master(cfg["master"])
        .config("spark.jars.packages", ",".join(cfg["packages"]))
    )
    for clave, valor in cfg.get("conf", {}).items():
        builder = builder.config(clave, valor)
    return builder.getOrCreate()


def main(ruta_parametros: str = "parameters.json") -> None:
    with open(ruta_parametros, encoding="utf-8") as f:
        params = json.load(f)
    spark = build_spark(params["spark"])
    try:
        modulo = importlib.import_module(params["etl"]["module"])
        etl = getattr(modulo, params["etl"]["class"])(spark, params)
        etl.run()
    finally:
        spark.stop()


if __name__ == "__main__":
    main(*sys.argv[1:2])
