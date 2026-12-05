import os
from typing import Dict
from pyspark.sql import DataFrame, SparkSession, Window
from pyspark.sql import functions as F


class VentasRegionCategoriaETL:
    """Ventas cruzadas por mercado, región, categoría y mes con participación porcentual."""

    def __init__(self, spark: SparkSession, params: dict):
        self.spark = spark
        self.params = params

    def _leer(self, tabla: str) -> DataFrame:
        src = self.params["source"]
        return (
            self.spark.read.format("jdbc")
            .option("url", src["url"])
            .option("driver", src["driver"])
            .option("dbtable", tabla)
            .option("user", os.environ[src["user_env"]])
            .option("password", os.environ[src["password_env"]])
            .option("fetchsize", src["fetchsize"])
            .load()
        )

    def extract(self) -> Dict[str, DataFrame]:
        return {k: self._leer(v) for k, v in self.params["source"]["tables"].items()}

    @staticmethod
    def unir_y_filtrar(t: Dict[str, DataFrame], estados: list) -> DataFrame:
        orders = (
            t["orders"]
            .filter(~F.col("order_status").isin(estados))
            .select("order_id", "order_date", "destination_location_id")
        )
        items = t["order_item"].select("order_id", "product_id", "quantity", "unit_price", "discount", "profit")
        products = t["product"].select("product_id", "category_id")
        categories = t["category"].select("category_id", "category_name")
        locations = t["location"].select(
            F.col("location_id").alias("destination_location_id"), "region_id"
        )
        regions = t["region"].select("region_id", "region_name", "market")
        return (
            items.join(orders, "order_id", "inner")
            .join(products, "product_id", "inner")
            .join(categories, "category_id", "left")
            .join(locations, "destination_location_id", "left")
            .join(regions, "region_id", "left")
            .withColumn(
                "net_sales",
                (F.col("unit_price") * F.col("quantity")) - F.coalesce(F.col("discount"), F.lit(0)),
            )
            .withColumn("anio", F.year("order_date"))
            .withColumn("mes", F.month("order_date"))
        )

    @staticmethod
    def agregar(df: DataFrame) -> DataFrame:
        return df.groupBy("market", "region_name", "category_name", "anio", "mes").agg(
            F.sum("quantity").alias("unidades"),
            F.round(F.sum("net_sales"), 2).alias("ventas_netas"),
            F.round(F.sum("profit"), 2).alias("ganancia_total"),
            F.countDistinct("order_id").alias("pedidos"),
        )

    @staticmethod
    def agregar_participacion(df: DataFrame) -> DataFrame:
        w = Window.partitionBy("region_name", "anio", "mes")
        return df.withColumn(
            "participacion_pct",
            F.round(F.col("ventas_netas") / F.sum("ventas_netas").over(w) * 100, 2),
        )

    def transform(self, t: Dict[str, DataFrame]) -> DataFrame:
        estados = self.params["business"]["excluded_status"]
        return (
            self.unir_y_filtrar(t, estados)
            .transform(self.agregar)
            .transform(self.agregar_participacion)
        )

    def load(self, df: DataFrame) -> None:
        tgt = self.params["target"]
        writer = df.write.format(tgt["format"]).mode(tgt["mode"]).option("compression", tgt["compression"])
        if tgt.get("partition_by"):
            writer = writer.partitionBy(*tgt["partition_by"])
        writer.save(tgt["path"])

    def run(self) -> None:
        df_final = self.transform(self.extract())
        df_final.orderBy(F.desc("ventas_netas")).show(10, truncate=False)
        self.load(df_final)
