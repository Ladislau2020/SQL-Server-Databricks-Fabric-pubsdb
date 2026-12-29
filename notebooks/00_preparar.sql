-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 00 · Preparar o Unity Catalog
-- MAGIC O catálogo tem de existir. Para o Fabric o conseguir ler, cria-o com uma localização tua em ADLS Gen2, e não no armazenamento por omissão da Databricks.

-- COMMAND ----------

CREATE WIDGET TEXT catalogo DEFAULT 'pubsdb_dev';
-- Com o Data Factory: abfss://landing@<conta>.dfs.core.windows.net/dev   ·   Com o extrator Python: deixa vazio
CREATE WIDGET TEXT landing DEFAULT '';

-- COMMAND ----------

USE CATALOG IDENTIFIER(:catalogo);

-- COMMAND ----------

CREATE SCHEMA IF NOT EXISTS bronze   COMMENT 'Tudo o que chegou do SQL Server, sem alterar e sem apagar';
CREATE SCHEMA IF NOT EXISTS silver   COMMENT 'Estado atual de cada tabela, limpo. Tem dados pessoais: acesso restrito';
CREATE SCHEMA IF NOT EXISTS gold     COMMENT 'Modelo em estrela, procedures migradas e métricas. Sem dados pessoais';
CREATE SCHEMA IF NOT EXISTS controlo COMMENT 'Marcas de leitura, execuções e resultados da paridade';
CREATE VOLUME IF NOT EXISTS bronze.checkpoints COMMENT 'Estado do Auto Loader';

-- COMMAND ----------

-- MAGIC %python
-- MAGIC # Volume externo se os ficheiros vierem do Data Factory, volume gerido se vierem do extrator Python
-- MAGIC cat, landing = dbutils.widgets.get("catalogo"), dbutils.widgets.get("landing").strip()
-- MAGIC nome = f"`{cat}`.bronze.landing"
-- MAGIC if landing:
-- MAGIC     spark.sql(f"CREATE EXTERNAL VOLUME IF NOT EXISTS {nome} LOCATION '{landing}'")
-- MAGIC else:
-- MAGIC     spark.sql(f"CREATE VOLUME IF NOT EXISTS {nome}")
-- MAGIC tipo = spark.sql(f"DESCRIBE VOLUME {nome}").first()["volume_type"]
-- MAGIC print("Volume landing:", tipo)
-- MAGIC assert (tipo == "EXTERNAL") == bool(landing), "O volume já existia com outro tipo. Se não tem nada de que precises, apaga-o e corre outra vez."

-- COMMAND ----------

CREATE TABLE IF NOT EXISTS controlo.marcas_silver (tabela STRING, lote STRING, atualizado_em TIMESTAMP);
CREATE TABLE IF NOT EXISTS controlo.marcas_cdf (destino STRING, origem STRING, versao BIGINT, atualizado_em TIMESTAMP);
CREATE TABLE IF NOT EXISTS controlo.execucoes (passo STRING, tabela STRING, lote STRING, tipo STRING, inseridas BIGINT, atualizadas BIGINT, apagadas BIGINT, em TIMESTAMP);
CREATE TABLE IF NOT EXISTS controlo.paridade (lote STRING, caso STRING, linhas_origem BIGINT, diferencas BIGINT, ok BOOLEAN, em TIMESTAMP);

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ### Uma só fórmula para o dinheiro
-- MAGIC O ERP calcula o valor da linha com `REAL` (precisão simples) e arredonda ao cêntimo com `CONVERT(money, ... / 100) * 100`.
-- MAGIC Se usarmos `DECIMAL`, 23 das 2155 linhas dão um cêntimo de diferença. Para bater certo, copiamos a conta tal como é, uma única vez, aqui.

-- COMMAND ----------

CREATE OR REPLACE FUNCTION silver.valor_linha(preco DECIMAL(19,4), qtd INT, desconto FLOAT)
RETURNS DECIMAL(19,4)
COMMENT 'Réplica de CONVERT(money, (UnitPrice*Quantity*(1-Discount)/100))*100'
RETURN CAST(round(CAST(CAST(CAST(CAST(preco * qtd AS FLOAT) * (CAST(1 AS FLOAT) - desconto) AS FLOAT) / 100 AS FLOAT) AS DOUBLE), 4) AS DECIMAL(19,4)) * 100;

CREATE OR REPLACE FUNCTION silver.valor_sem_arredondar(preco DECIMAL(19,4), qtd INT, desconto FLOAT)
RETURNS DOUBLE
COMMENT 'Réplica de Quantity*(1-Discount)*UnitPrice, em REAL'
RETURN CAST(CAST(CAST(CAST(qtd AS FLOAT) * (CAST(1 AS FLOAT) - desconto) AS FLOAT) * CAST(preco AS FLOAT) AS FLOAT) AS DOUBLE);
