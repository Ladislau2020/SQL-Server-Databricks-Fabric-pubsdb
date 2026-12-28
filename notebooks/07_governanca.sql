-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 07 · Governação: quem vê o quê
-- MAGIC Corre uma vez por ambiente, por um administrador. Cria antes os grupos `pubsdb_engenharia` e `pubsdb_analistas` na consola da conta.

-- COMMAND ----------

CREATE WIDGET TEXT catalogo DEFAULT 'pubsdb_dev';

-- COMMAND ----------

USE CATALOG IDENTIFIER(:catalogo);

-- COMMAND ----------

-- Os analistas só veem a Gold. A Bronze e a Silver têm dados pessoais.
GRANT USE SCHEMA, SELECT, EXECUTE ON SCHEMA gold TO `pubsdb_analistas`;
GRANT USE SCHEMA, SELECT, EXECUTE, MODIFY ON SCHEMA silver TO `pubsdb_engenharia`;
GRANT USE SCHEMA, SELECT, MODIFY, READ VOLUME, WRITE VOLUME ON SCHEMA bronze TO `pubsdb_engenharia`;
-- Falta dar USE CATALOG aos dois grupos, no Catalog Explorer: o nome do catálogo muda com o ambiente.

-- COMMAND ----------

-- Etiquetas: qualquer pessoa consegue procurar onde há dados pessoais
ALTER TABLE silver.nw_employees SET TAGS ('dados_pessoais' = 'sim');
ALTER TABLE silver.nw_customers SET TAGS ('dados_pessoais' = 'sim');
ALTER TABLE silver.pubs_authors SET TAGS ('dados_pessoais' = 'sim');
ALTER TABLE silver.pubs_employee SET TAGS ('dados_pessoais' = 'sim');

-- COMMAND ----------

-- Quem precisa mesmo dos vendedores vê esta vista, com os dados pessoais tapados
CREATE OR REPLACE VIEW gold.vendedores_protegido AS
SELECT employee_id, first_name, last_name, title,
       CASE WHEN is_account_group_member('pubsdb_engenharia') THEN home_phone ELSE '***' END AS home_phone,
       CASE WHEN is_account_group_member('pubsdb_engenharia') THEN birth_date END AS birth_date
FROM silver.nw_employees;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ### Saúde do pipeline

-- COMMAND ----------

SELECT max(to_timestamp(lote, "yyyyMMdd'T'HHmmss'Z'")) AS ultimo_lote,
       timestampdiff(HOUR, max(to_timestamp(lote, "yyyyMMdd'T'HHmmss'Z'")), current_timestamp()) AS horas_de_atraso
FROM controlo.paridade;

-- COMMAND ----------

-- Quanto gastou este projeto em DBU, por dia? (precisa de acesso às system tables)
SELECT usage_date, billing_origin_product, sum(usage_quantity) AS dbu
FROM system.billing.usage WHERE usage_date >= current_date() - INTERVAL 14 DAYS
GROUP BY ALL ORDER BY usage_date DESC, dbu DESC;
