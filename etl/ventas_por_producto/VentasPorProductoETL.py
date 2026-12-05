import os
from typing import Dict
from pyspark.sql import DataFrame, SparkSession, Window
from pyspark.sql import functions as F


class VentasPorProductoETL:
    """Unidades, ventas netas, ganancia y ranking global y por categoría."""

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
        orders = t["orders"].filter(~F.col("order_status").isin(estados)).select("order_id")
        products = t["product"].select("product_id", "product_name", "category_id")
        categories = t["category"].select("category_id", "category_name")
        return (
            t["order_item"]
            .select("order_id", "product_id", "quantity", "unit_price", "discount", "profit")
            .join(orders, "order_id", "inner")
            .join(products, "product_id", "inner")
            .join(categories, "category_id", "left")
            .withColumn(
                "net_sales",
                (F.col("unit_price") * F.col("quantity")) - F.coalesce(F.col("discount"), F.lit(0)),
            )
        )

    @staticmethod
    def agregar_por_producto(df: DataFrame) -> DataFrame:
        return df.groupBy("product_id", "product_name", "category_id", "category_name").agg(
            F.sum("quantity").alias("unidades"),
            F.round(F.sum("net_sales"), 2).alias("ventas_netas"),
            F.round(F.sum("profit"), 2).alias("ganancia_total"),
            F.countDistinct("order_id").alias("pedidos"),
        )

    @staticmethod
    def agregar_rankings(df: DataFrame) -> DataFrame:
        w_global = Window.orderBy(F.desc("ventas_netas"))
        w_cat = Window.partitionBy("category_id").orderBy(F.desc("ventas_netas"))
        return (
            df.withColumn("ranking_global", F.dense_rank().over(w_global))
            .withColumn("ranking_categoria", F.dense_rank().over(w_cat))
        )

    def transform(self, t: Dict[str, DataFrame]) -> DataFrame:
        estados = self.params["business"]["excluded_status"]
        return (
            self.unir_y_filtrar(t, estados)
            .transform(self.agregar_por_producto)
            .transform(self.agregar_rankings)
        )

    def load(self, df: DataFrame) -> None:
        tgt = self.params["target"]
        writer = df.write.format(tgt["format"]).mode(tgt["mode"]).option("compression", tgt["compression"])
        if tgt.get("partition_by"):
            writer = writer.partitionBy(*tgt["partition_by"])
        writer.save(tgt["path"])

    def run(self) -> None:
        df_final = self.transform(self.extract())
        df_final.orderBy("ranking_global").show(10, truncate=False)
        self.load(df_final)
