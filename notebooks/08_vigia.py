# Databricks notebook source
# MAGIC %md
# MAGIC # 08 · Vigia: chegaram dados hoje, e estão certos?
# MAGIC Se a tua máquina estiver desligada, nada corre e nada falha. É o pior tipo de avaria: silenciosa.
# MAGIC Este notebook corre todos os dias, pergunta há quanto tempo não chegam dados e avisa no Teams.
# MAGIC
# MAGIC O endereço do Teams é um segredo: quem o tiver pode escrever no canal. Fica num *secret scope* do Databricks.

# COMMAND ----------

import sys, os
sys.path.append(os.path.abspath(".."))
import requests
from comum.vigia import avaliar, cartao_teams

dbutils.widgets.text("catalogo", "pubsdb_dev")
dbutils.widgets.text("scope", "pubsdb")
CAT, SCOPE = dbutils.widgets.get("catalogo"), dbutils.widgets.get("scope")

# COMMAND ----------

r = spark.sql(f"""
    WITH ultimo AS (SELECT max(lote) AS lote FROM `{CAT}`.controlo.paridade)
    SELECT timestampdiff(HOUR, to_timestamp(max(p.lote), "yyyyMMdd'T'HHmmss'Z'"), current_timestamp()) AS horas,
           -- se o mesmo lote foi validado mais do que uma vez, conta a última
           bool_and(p.ok) AS ok
    FROM (SELECT *, row_number() OVER (PARTITION BY caso ORDER BY em DESC) AS n FROM `{CAT}`.controlo.paridade
          WHERE lote = (SELECT lote FROM ultimo)) p
    WHERE p.n = 1""").first()
tudo_bem, mensagem = avaliar(r["horas"], bool(r["ok"]))
print(mensagem)

# COMMAND ----------

try:
    webhook = dbutils.secrets.get(SCOPE, "teams_webhook")
except Exception:
    webhook = None
    print(f"Sem o segredo {SCOPE}/teams_webhook: não aviso no Teams.")

if webhook:
    try:
        requests.post(webhook, json=cartao_teams(tudo_bem, mensagem, CAT), timeout=30).raise_for_status()
    except requests.RequestException as e:
        # O texto do erro pode trazer o endereço. Mostramos só o tipo.
        print("Não consegui avisar no Teams:", type(e).__name__)

if not tudo_bem:
    raise AssertionError(mensagem)   # o job falha, e o Databricks envia também um e-mail
