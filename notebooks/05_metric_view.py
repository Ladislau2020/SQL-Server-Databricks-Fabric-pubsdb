# Databricks notebook source
# MAGIC %md
# MAGIC # 05 · Metric view: as métricas definidas uma vez, no Unity Catalog
# MAGIC "Quanto vendemos em 1997?" tem duas respostas no ERP. Aqui a receita é uma só, e quem pergunta escolhe a data: `ano_encomenda` ou `ano_expedicao`.

# COMMAND ----------

dbutils.widgets.text("catalogo", "pubsdb_dev")
CAT = dbutils.widgets.get("catalogo")
spark.sql(f"USE CATALOG `{CAT}`")

# As colunas usadas nas medidas também estão em fields: sem isso, a publicação para o Power BI deixa cair as medidas.
YAML = f"""
version: 1.1
comment: "Métricas oficiais de vendas. Valores na moeda do ERP."
source: {CAT}.gold.fct_vendas
joins:
  - name: dim_produto
    source: {CAT}.gold.dim_produto
    "on": source.product_id = dim_produto.product_id
  - name: dim_cliente
    source: {CAT}.gold.dim_cliente
    "on": source.customer_id = dim_cliente.customer_id
  - name: dim_vendedor
    source: {CAT}.gold.dim_vendedor
    "on": source.employee_id = dim_vendedor.employee_id
fields:
  - name: ano_encomenda
    expr: year(source.data_encomenda)
  - name: mes_encomenda
    expr: date_trunc('MONTH', source.data_encomenda)
  - name: ano_expedicao
    expr: year(source.data_expedicao)
  - name: categoria
    expr: dim_produto.categoria
  - name: produto
    expr: dim_produto.produto
  - name: cliente
    expr: dim_cliente.cliente
  - name: pais
    expr: dim_cliente.pais
  - name: vendedor
    expr: dim_vendedor.vendedor
  - name: order_id
    expr: source.order_id
  - name: quantidade
    expr: source.quantidade
  - name: valor_bruto
    expr: source.valor_bruto
  - name: valor_liquido
    expr: source.valor_liquido
measures:
  - name: receita
    expr: SUM(valor_liquido)
    comment: "Valor depois do desconto, com o arredondamento do ERP"
  - name: encomendas
    expr: COUNT(DISTINCT order_id)
  - name: unidades
    expr: SUM(quantidade)
  - name: descontos
    expr: SUM(valor_bruto) - SUM(valor_liquido)
  - name: ticket_medio
    expr: SUM(valor_liquido) / COUNT(DISTINCT order_id)
"""
spark.sql(f"CREATE OR REPLACE VIEW gold.metricas_vendas WITH METRICS LANGUAGE YAML AS $${YAML}$$")

# COMMAND ----------

display(spark.sql("""
  SELECT 'por data de encomenda' AS definicao, MEASURE(receita) AS vendas_1997 FROM gold.metricas_vendas WHERE ano_encomenda = 1997
  UNION ALL
  SELECT 'por data de expedição', MEASURE(receita) FROM gold.metricas_vendas WHERE ano_expedicao = 1997"""))
