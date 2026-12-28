-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 04 · As 11 stored procedures, migradas
-- MAGIC Cada procedure passa a uma função do Unity Catalog, com os mesmos parâmetros e as mesmas colunas, pela mesma ordem.
-- MAGIC Uma função pode ser chamada em SQL, num dashboard ou pelo Genie, e tem permissões próprias.

-- COMMAND ----------

CREATE WIDGET TEXT catalogo DEFAULT 'pubsdb_dev';

-- COMMAND ----------

USE CATALOG IDENTIFIER(:catalogo);

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.byroyalty(p_percentagem INT)
RETURNS TABLE (au_id STRING)
RETURN SELECT ta.au_id FROM silver.pubs_titleauthor ta WHERE ta.royaltyper = p_percentagem;

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.cust_order_hist(p_cliente STRING)
RETURNS TABLE (product_name STRING, total BIGINT)
RETURN SELECT p.product_name, sum(d.quantity)
  FROM silver.nw_orders o JOIN silver.nw_order_details d ON d.order_id = o.order_id JOIN silver.nw_products p ON p.product_id = d.product_id
  WHERE upper(o.customer_id) = upper(rtrim(p_cliente)) GROUP BY p.product_name;

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.cust_orders_detail(p_encomenda INT)
RETURNS TABLE (product_name STRING, unit_price DECIMAL(19,4), quantity INT, discount INT, extended_price DECIMAL(19,4))
RETURN SELECT p.product_name, CAST(round(d.unit_price, 2) AS DECIMAL(19,4)), CAST(d.quantity AS INT),
         CAST(CAST(d.discount * CAST(100 AS FLOAT) AS FLOAT) AS INT),
         CAST(round(CAST(round(silver.valor_sem_arredondar(d.unit_price, d.quantity, d.discount), 4) AS DECIMAL(19,4)), 2) AS DECIMAL(19,4))
  FROM silver.nw_order_details d JOIN silver.nw_products p ON p.product_id = d.product_id
  WHERE d.order_id = p_encomenda;

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.cust_orders_orders(p_cliente STRING)
RETURNS TABLE (order_id INT, order_date DATE, required_date DATE, shipped_date DATE)
RETURN SELECT o.order_id, CAST(o.order_date AS DATE), CAST(o.required_date AS DATE), CAST(o.shipped_date AS DATE)
  FROM silver.nw_orders o WHERE upper(o.customer_id) = upper(rtrim(p_cliente));

-- COMMAND ----------

CREATE OR REPLACE VIEW gold.order_subtotals AS
SELECT order_id, sum(valor_liquido) AS subtotal FROM gold.fct_vendas GROUP BY order_id;

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.employee_sales_by_country(p_inicio DATE, p_fim DATE)
RETURNS TABLE (country STRING, last_name STRING, first_name STRING, shipped_date DATE, order_id INT, sale_amount DECIMAL(29,4))
RETURN SELECT e.country, e.last_name, e.first_name, CAST(o.shipped_date AS DATE), o.order_id, s.subtotal
  FROM silver.nw_orders o JOIN silver.nw_employees e ON e.employee_id = o.employee_id JOIN gold.order_subtotals s ON s.order_id = o.order_id
  WHERE o.shipped_date BETWEEN p_inicio AND p_fim;

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.sales_by_year(p_inicio DATE, p_fim DATE)
RETURNS TABLE (shipped_date DATE, order_id INT, subtotal DECIMAL(29,4), year STRING)
RETURN SELECT CAST(o.shipped_date AS DATE), o.order_id, s.subtotal, CAST(year(o.shipped_date) AS STRING)
  FROM silver.nw_orders o JOIN gold.order_subtotals s ON s.order_id = o.order_id
  WHERE o.shipped_date BETWEEN p_inicio AND p_fim;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ### Comportamentos estranhos que mantemos de propósito
-- MAGIC - `SalesByCategory` troca qualquer ano que não seja 1996, 1997 ou 1998 por 1998, **sem avisar**.
-- MAGIC - `reptq3` tem um `AND`/`OR` sem parênteses: os livros de cozinha entram sempre, com qualquer preço.
-- MAGIC
-- MAGIC Primeiro provamos que é igual. Corrigir é uma decisão do negócio, com data e com aviso, nunca um efeito secundário da migração.

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.sales_by_category(p_categoria STRING, p_ano STRING DEFAULT '1998')
RETURNS TABLE (product_name STRING, total_purchase DECIMAL(38,0))
RETURN SELECT p.product_name, CAST(round(sum(CAST(silver.valor_sem_arredondar(d.unit_price, d.quantity, d.discount) AS DECIMAL(14,2))), 0) AS DECIMAL(38,0))
  FROM silver.nw_order_details d JOIN silver.nw_orders o ON o.order_id = d.order_id
  JOIN silver.nw_products p ON p.product_id = d.product_id JOIN silver.nw_categories c ON c.category_id = p.category_id
  WHERE lower(c.category_name) = lower(rtrim(p_categoria))
    AND CAST(year(o.order_date) AS STRING) = CASE WHEN p_ano IN ('1996', '1997', '1998') THEN p_ano ELSE '1998' END
  GROUP BY p.product_name;

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.ten_most_expensive_products()
RETURNS TABLE (ten_most_expensive_products STRING, unit_price DECIMAL(19,4))
RETURN SELECT p.product_name, p.unit_price FROM silver.nw_products p ORDER BY p.unit_price DESC LIMIT 10;

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.reptq1()
RETURNS TABLE (pub_id STRING, avg_price DECIMAL(19,4))
RETURN SELECT CASE WHEN grouping(t.pub_id) = 1 THEN 'ALL' ELSE t.pub_id END, CAST(avg(t.price) AS DECIMAL(19,4))
  FROM silver.pubs_titles t WHERE t.price IS NOT NULL GROUP BY ROLLUP (t.pub_id);

-- COMMAND ----------

-- No SQL Server, a média de um INT é um INT, sem casas decimais. Por isso usamos div em vez de avg.
CREATE OR REPLACE FUNCTION gold.reptq2()
RETURNS TABLE (type STRING, pub_id STRING, avg_ytd_sales BIGINT)
RETURN SELECT CASE WHEN grouping(t.type) = 1 THEN 'ALL' ELSE t.type END, CASE WHEN grouping(t.pub_id) = 1 THEN 'ALL' ELSE t.pub_id END,
         sum(t.ytd_sales) div nullif(count(t.ytd_sales), 0)
  FROM silver.pubs_titles t WHERE t.pub_id IS NOT NULL GROUP BY ROLLUP (t.pub_id, t.type);

-- COMMAND ----------

CREATE OR REPLACE FUNCTION gold.reptq3(p_minimo DECIMAL(19,4), p_maximo DECIMAL(19,4), p_tipo STRING)
RETURNS TABLE (pub_id STRING, type STRING, cnt BIGINT)
RETURN SELECT CASE WHEN grouping(t.pub_id) = 1 THEN 'ALL' ELSE t.pub_id END, CASE WHEN grouping(t.type) = 1 THEN 'ALL' ELSE t.type END, count(t.title_id)
  FROM silver.pubs_titles t
  WHERE (t.price > p_minimo AND t.price < p_maximo AND lower(t.type) = lower(rtrim(p_tipo))) OR lower(t.type) LIKE '%cook%'
  GROUP BY ROLLUP (t.pub_id, t.type);

-- COMMAND ----------

SELECT * FROM gold.sales_by_category('Beverages', '1997') ORDER BY total_purchase DESC;
