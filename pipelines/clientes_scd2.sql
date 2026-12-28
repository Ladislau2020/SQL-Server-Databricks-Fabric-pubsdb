-- Extra: histórico de clientes (SCD tipo 2) com Lakeflow Spark Declarative Pipelines.
-- O mesmo problema da Silver, resolvido de forma declarativa: a ordem e os deletes ficam por conta do AUTO CDC.
CREATE OR REFRESH STREAMING TABLE clientes_historico
COMMENT 'Uma linha por versão de cada cliente, com __START_AT e __END_AT';

CREATE FLOW clientes_historico_cdc AS AUTO CDC INTO clientes_historico
FROM (
  SELECT rtrim(CustomerID) AS customer_id, CompanyName AS cliente, City AS cidade, Country AS pais, _op, _seq
  FROM STREAM bronze.nw_customers
)
KEYS (customer_id)
APPLY AS DELETE WHEN _op = 'D'
SEQUENCE BY _seq
COLUMNS * EXCEPT (_op, _seq)
STORED AS SCD TYPE 2;
