# Databricks notebook source
# MAGIC %md
# MAGIC # 02 · Silver: o estado atual de cada tabela
# MAGIC Aplica os lotes da Bronze por ordem: inserts, updates e deletes. As tabelas têm **Change Data Feed** ligado, para a Gold saber o que mudou.

# COMMAND ----------

import sys, os
sys.path.append(os.path.abspath(".."))
from comum.contrato import ler_contrato, snake
from comum.sqlgen import META, sql_merge_silver, sql_origem_silver

dbutils.widgets.text("catalogo", "pubsdb_dev")
CAT = dbutils.widgets.get("catalogo")
spark.sql(f"USE CATALOG `{CAT}`")
TECNICAS = set(META) | {"_ficheiro", "_ingestao_ts", "_rescued_data"}

# COMMAND ----------

def tratar(t):
    nome, chaves = t["destino"], t["chaves"]
    bronze, silver = f"bronze.{nome}", f"silver.{nome}"
    campos = [f for f in spark.table(bronze).schema if f.name not in TECNICAS]
    colunas = [(f.name, f.dataType.simpleString() == "string") for f in campos]

    linha = spark.sql(f"SELECT max(lote) FROM controlo.marcas_silver WHERE tabela = '{nome}'").first()
    ultimo = linha[0] or ""
    lotes = [r[0] for r in spark.sql(f"SELECT DISTINCT _lote FROM {bronze} WHERE _lote > '{ultimo}' ORDER BY _lote").collect()]
    if not lotes:
        return

    ddl = ", ".join(f"{snake(f.name)} {f.dataType.simpleString()}" for f in campos)
    spark.sql(f"CREATE TABLE IF NOT EXISTS {silver} ({ddl}, _hash STRING, _seq STRING, _lote STRING) "
              "TBLPROPERTIES (delta.enableChangeDataFeed = true)")
    existentes = set(spark.table(silver).columns)
    for f in campos:   # coluna nova na origem
        if snake(f.name) not in existentes:
            spark.sql(f"ALTER TABLE {silver} ADD COLUMN {snake(f.name)} {f.dataType.simpleString()}")

    if not chaves:   # sem chave primária: vale a última cópia completa
        sel = ", ".join(f"{'rtrim(' + c + ')' if s else c} AS {snake(c)}" for c, s in colunas)
        spark.sql(f"INSERT OVERWRITE {silver} BY NAME SELECT {sel}, CAST(NULL AS STRING) AS _hash, _seq, _lote FROM {bronze} WHERE _lote = '{lotes[-1]}'")
        gravar(nome, lotes[-1], "completa", (spark.table(silver).count(), 0, 0))
        return

    for lote in lotes:
        completo = spark.sql(f"SELECT 1 FROM {bronze} WHERE _lote = '{lote}' AND _op = 'S' LIMIT 1").count() == 1
        m = spark.sql(sql_merge_silver(silver, sql_origem_silver(bronze, chaves, colunas, lote), chaves, colunas, completo)).first()
        gravar(nome, lote, "completa" if completo else "alterações", (m["num_inserted_rows"], m["num_updated_rows"], m["num_deleted_rows"]))


def gravar(nome, lote, tipo, n):
    spark.sql(f"INSERT INTO controlo.execucoes VALUES ('silver', '{nome}', '{lote}', '{tipo}', {n[0]}, {n[1]}, {n[2]}, current_timestamp())")
    spark.sql(f"INSERT INTO controlo.marcas_silver VALUES ('{nome}', '{lote}', current_timestamp())")
    print(f"{nome:<26}{lote}  {tipo:<12} +{n[0]} ~{n[1]} -{n[2]}")


for t in ler_contrato()["tabelas"]:
    tratar(t)

# COMMAND ----------

# MAGIC %md
# MAGIC ### Regras de qualidade
# MAGIC As graves param o job. As outras ficam registadas.

# COMMAND ----------

regras = {
    "linhas sem encomenda": ("silver.nw_order_details d LEFT ANTI JOIN silver.nw_orders o ON o.order_id = d.order_id", True),
    "linhas sem produto": ("silver.nw_order_details d LEFT ANTI JOIN silver.nw_products p ON p.product_id = d.product_id", True),
    "quantidade ou desconto fora dos limites": ("silver.nw_order_details WHERE quantity <= 0 OR discount NOT BETWEEN 0 AND 1", True),
    "expedida antes de encomendada": ("silver.nw_orders WHERE shipped_date < order_date", False),
    "livros sem preço": ("silver.pubs_titles WHERE price IS NULL", False),
}
graves = []
for regra, (de, grave) in regras.items():
    n = spark.sql(f"SELECT count(*) FROM {de}").first()[0]
    print(f"{'ERRO ' if n and grave else 'aviso' if n else 'ok   '} {regra}: {n}")
    if n and grave:
        graves.append(regra)
if graves:
    raise AssertionError(f"Qualidade: {graves}")
