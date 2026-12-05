import os
from typing import Dict, Optional
from pyspark.sql import DataFrame, SparkSession
from pyspark.sql import functions as F


class ClienteValorETL:
    """Perfil RFM del cliente: pedidos, gasto total, recencia y segmento."""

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
    def resumir_compras(t: Dict[str, DataFrame], estados: list) -> DataFrame:
        orders = (
            t["orders"]
            .filter(~F.col("order_status").isin(estados))
            .select("order_id", "customer_id", "order_date")
        )
        items = t["order_item"].select("order_id", "quantity", "unit_price", "discount", "profit")
        return (
            orders.join(items, "order_id", "inner")
            .withColumn(
                "net_sales",
                (F.col("unit_price") * F.col("quantity")) - F.coalesce(F.col("discount"), F.lit(0)),
            )
            .groupBy("customer_id")
            .agg(
                F.countDistinct("order_id").alias("pedidos"),
                F.round(F.sum("net_sales"), 2).alias("gasto_total"),
                F.round(F.sum("profit"), 2).alias("ganancia_total"),
                F.min("order_date").alias("primera_compra"),
                F.max("order_date").alias("ultima_compra"),
            )
        )

    @staticmethod
    def unir_clientes(clientes: DataFrame):
        base = clientes.select("customer_id", "first_name", "last_name", "segment")
        return lambda compras: (
            base.join(compras, "customer_id", "left")
            .fillna({"pedidos": 0, "gasto_total": 0.0, "ganancia_total": 0.0})
        )

    @staticmethod
    def agregar_recencia(fecha_ref: Optional[str]):
        ref = F.to_date(F.lit(fecha_ref)) if fecha_ref else F.current_date()
        return lambda df: df.withColumn("recencia_dias", F.datediff(ref, F.to_date("ultima_compra")))

    @staticmethod
    def segmentar(u: dict):
        return lambda df: df.withColumn(
            "segmento_valor",
            F.when(F.col("pedidos") == 0, "SIN_COMPRAS")
            .when(F.col("recencia_dias") > u["inactivo_dias"], "INACTIVO")
            .when(F.col("gasto_total") >= u["vip_min_gasto"], "VIP")
            .when(F.col("pedidos") >= u["frecuente_min_pedidos"], "FRECUENTE")
            .otherwise("OCASIONAL"),
        )

    def transform(self, t: Dict[str, DataFrame]) -> DataFrame:
        b = self.params["business"]
        return (
            self.resumir_compras(t, b["excluded_status"])
            .transform(self.unir_clientes(t["customer"]))
            .transform(self.agregar_recencia(b.get("reference_date")))
            .transform(self.segmentar(b["segments"]))
        )

    def load(self, df: DataFrame) -> None:
        tgt = self.params["target"]
        writer = df.write.format(tgt["format"]).mode(tgt["mode"]).option("compression", tgt["compression"])
        if tgt.get("partition_by"):
            writer = writer.partitionBy(*tgt["partition_by"])
        writer.save(tgt["path"])

    def run(self) -> None:
        df_final = self.transform(self.extract())
        df_final.groupBy("segmento_valor").count().orderBy(F.desc("count")).show()
        self.load(df_final)
