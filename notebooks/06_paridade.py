# Databricks notebook source
# MAGIC %md
# MAGIC # 06 · Paridade: o Databricks dá o mesmo que o SQL Server?
# MAGIC O extrator correu as procedures no SQL Server, na mesma fotografia dos dados. Aqui corremos as nossas e comparamos linha a linha.
# MAGIC Se houver uma diferença, o job falha.

# COMMAND ----------

import sys, os
sys.path.append(os.path.abspath(".."))
from comum.contrato import ler_contrato
from comum.paridade import comparar, para_longo

dbutils.widgets.text("catalogo", "pubsdb_dev")
CAT = dbutils.widgets.get("catalogo")
spark.sql(f"USE CATALOG `{CAT}`")

# COMMAND ----------

lote = spark.sql("SELECT max(_lote) FROM bronze.paridade_origem").first()[0]
verdade = {}
for r in spark.sql(f"SELECT caso, chave, metrica, valor FROM bronze.paridade_origem WHERE _lote = '{lote}'").collect():
    verdade.setdefault(r[0], []).append(tuple(r))

falhas, resumo = [], []
for c in ler_contrato()["paridade"]:
    nosso = para_longo(c["caso"], [tuple(r) for r in spark.sql(c["destino"]).collect()], c["chave"], c["metricas"])
    origem = verdade.get(c["caso"], [])
    dif = comparar(origem, nosso, c.get("tolerancia", 0))
    ok = not dif and len(origem) > 0   # um caso sem linhas na origem não prova nada
    resumo.append((lote, c["caso"], len(origem), len(dif), ok))
    print(f"{'ok   ' if ok else 'FALHA'} {c['caso']:<36}{len(origem):>5} valores {len(dif):>4} diferenças")
    if not ok:
        falhas.append(c["caso"])
        for d in dif[:5]:
            print("       ", d)

spark.createDataFrame(resumo, "lote STRING, caso STRING, linhas_origem BIGINT, diferencas BIGINT, ok BOOLEAN").createOrReplaceTempView("r")
spark.sql("INSERT INTO controlo.paridade SELECT *, current_timestamp() FROM r")

# COMMAND ----------

if falhas:
    raise AssertionError(f"Sem paridade em: {falhas}")
print("Paridade total: as procedures, a Gold e a metric view dão os números do SQL Server.")
