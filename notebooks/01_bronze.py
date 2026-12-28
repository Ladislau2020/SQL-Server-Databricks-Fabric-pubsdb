# Databricks notebook source
# MAGIC %md
# MAGIC # 01 · Bronze com Auto Loader
# MAGIC Cada ficheiro do extrator é acrescentado, sem alterar nada. A Bronze é o histórico: daqui conseguimos reconstruir tudo.

# COMMAND ----------

import sys, os
sys.path.append(os.path.abspath(".."))
from concurrent.futures import ThreadPoolExecutor
from pyspark.sql import functions as F
from comum.contrato import ler_contrato

dbutils.widgets.text("catalogo", "pubsdb_dev")
CAT = dbutils.widgets.get("catalogo")
LANDING, CHECK = f"/Volumes/{CAT}/bronze/landing", f"/Volumes/{CAT}/bronze/checkpoints"

# COMMAND ----------

def carregar(nome, tabela):
    (spark.readStream.format("cloudFiles")
        .option("cloudFiles.format", "parquet")
        .option("cloudFiles.schemaLocation", f"{CHECK}/{nome}")
        .option("cloudFiles.schemaEvolutionMode", "addNewColumns")   # coluna nova: para uma vez, regista-a, e a repetição do job continua
        .load(f"{LANDING}/{nome}/")
        .withColumn("_ficheiro", F.col("_metadata.file_path"))
        .withColumn("_ingestao_ts", F.current_timestamp())
        .writeStream.option("checkpointLocation", f"{CHECK}/{nome}").option("mergeSchema", "true")
        .trigger(availableNow=True).toTable(f"`{CAT}`.{tabela}").awaitTermination())
    return tabela

destinos = [(t["destino"], f"bronze.{t['destino']}") for t in ler_contrato()["tabelas"]] + [("paridade", "bronze.paridade_origem")]
with ThreadPoolExecutor(4) as ex:
    for t in ex.map(lambda d: carregar(*d), destinos):
        print("ok", t)

# COMMAND ----------

display(spark.sql(f"SELECT _lote, _modo, _op, count(*) AS linhas FROM `{CAT}`.bronze.nw_products GROUP BY ALL ORDER BY _lote"))
