import os
from typing import Dict
from pyspark.sql import DataFrame, SparkSession, Window
from pyspark.sql import functions as F


class EstadoPedidosETL:
    """Embudo diario de pedidos por estado con participación y tasa de cancelación."""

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
    def unir_ordenes_y_monto(t: Dict[str, DataFrame]) -> DataFrame:
        montos = (
            t["order_item"]
            .withColumn(
                "net_sales",
                (F.col("unit_price") * F.col("quantity")) - F.coalesce(F.col("discount"), F.lit(0)),
            )
            .groupBy("order_id")
            .agg(F.round(F.sum("net_sales"), 2).alias("monto_orden"))
        )
        return (
            t["orders"]
            .select("order_id", "order_date", "order_status")
            .join(montos, "order_id", "left")
            .withColumn("dia", F.to_date("order_date"))
            .withColumn("anio", F.year("dia"))
        )

    @staticmethod
    def agregar_por_dia_estado(df: DataFrame) -> DataFrame:
        return df.groupBy("anio", "dia", "order_status").agg(
            F.count("order_id").alias("pedidos"),
            F.round(F.sum("monto_orden"), 2).alias("monto_total"),
        )

    @staticmethod
    def agregar_proporciones(estado_cancelado: str):
        def f(df: DataFrame) -> DataFrame:
            w = Window.partitionBy("dia")
            total_dia = F.sum("pedidos").over(w)
            canceladas = F.sum(
                F.when(F.col("order_status") == estado_cancelado, F.col("pedidos")).otherwise(0)
            ).over(w)
            return (
                df.withColumn("pedidos_dia", total_dia)
                .withColumn("participacion_pct", F.round(F.col("pedidos") / total_dia * 100, 2))
                .withColumn("tasa_cancelacion_dia", F.round(canceladas / total_dia * 100, 2))
            )
        return f

    def transform(self, t: Dict[str, DataFrame]) -> DataFrame:
        cancelado = self.params["business"]["cancel_status"]
        return (
            self.unir_ordenes_y_monto(t)
            .transform(self.agregar_por_dia_estado)
            .transform(self.agregar_proporciones(cancelado))
        )

    def load(self, df: DataFrame) -> None:
        tgt = self.params["target"]
        writer = df.write.format(tgt["format"]).mode(tgt["mode"]).option("compression", tgt["compression"])
        if tgt.get("partition_by"):
            writer = writer.partitionBy(*tgt["partition_by"])
        writer.save(tgt["path"])

    def run(self) -> None:
        df_final = self.transform(self.extract())
        df_final.orderBy(F.desc("dia"), F.desc("pedidos")).show(10, truncate=False)
        self.load(df_final)
