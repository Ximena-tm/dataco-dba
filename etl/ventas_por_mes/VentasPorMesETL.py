import os
from typing import Dict
from pyspark.sql import DataFrame, SparkSession, Window
from pyspark.sql import functions as F


class VentasPorMesETL:
    """Ingreso neto, ganancia, pedidos, ticket promedio y variación mensual."""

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
        return {
            nombre: self._leer(tabla)
            for nombre, tabla in self.params["source"]["tables"].items()
        }

    @staticmethod
    def unir_y_filtrar(tablas: Dict[str, DataFrame], estados_excluidos: list) -> DataFrame:
        orders = (
            tablas["orders"]
            .filter(~F.col("order_status").isin(estados_excluidos))
            .select("order_id", "customer_id", "order_date")
        )
        items = tablas["order_item"].select(
            "order_id", "quantity", "unit_price", "discount", "profit"
        )
        return orders.join(items, on="order_id", how="inner")

    @staticmethod
    def calcular_metricas_linea(df: DataFrame) -> DataFrame:
        return (
            df.withColumn(
                "net_sales",
                (F.col("unit_price") * F.col("quantity")) - F.coalesce(F.col("discount"), F.lit(0)),
            )
            .withColumn("anio", F.year("order_date"))
            .withColumn("mes", F.month("order_date"))
        )

    @staticmethod
    def agregar_por_mes(df: DataFrame) -> DataFrame:
        return df.groupBy("anio", "mes").agg(
            F.countDistinct("order_id").alias("pedidos"),
            F.countDistinct("customer_id").alias("clientes_activos"),
            F.round(F.sum("net_sales"), 2).alias("ventas_netas"),
            F.round(F.sum("profit"), 2).alias("ganancia_total"),
            F.round(F.sum("net_sales") / F.countDistinct("order_id"), 2).alias("ticket_promedio"),
        )

    @staticmethod
    def agregar_variacion(df: DataFrame) -> DataFrame:
        w = Window.orderBy("anio", "mes")
        previo = F.lag("ventas_netas").over(w)
        return (
            df.withColumn("ventas_mes_anterior", previo)
            .withColumn(
                "variacion_pct",
                F.round((F.col("ventas_netas") - previo) / previo * 100, 2),
            )
        )

    def transform(self, tablas: Dict[str, DataFrame]) -> DataFrame:
        estados = self.params["business"]["excluded_status"]
        return (
            self.unir_y_filtrar(tablas, estados)
            .transform(self.calcular_metricas_linea)
            .transform(self.agregar_por_mes)
            .transform(self.agregar_variacion)
        )

    def load(self, df: DataFrame) -> None:
        tgt = self.params["target"]
        writer = (
            df.write.format(tgt["format"])
            .mode(tgt["mode"])
            .option("compression", tgt["compression"])
        )
        if tgt.get("partition_by"):
            writer = writer.partitionBy(*tgt["partition_by"])
        writer.save(tgt["path"])

    def run(self) -> None:
        df_final = self.transform(self.extract())
        df_final.orderBy("anio", "mes").show(12, truncate=False)
        self.load(df_final)
