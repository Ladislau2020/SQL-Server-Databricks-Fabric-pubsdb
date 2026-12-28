# Databricks notebook source
# MAGIC %md
# MAGIC # 03 · Gold: modelo em estrela, alimentado pelo Change Data Feed
# MAGIC As dimensões são pequenas e recriam-se. Na tabela de factos, o CDF diz-nos **que encomendas mudaram** e só essas são recalculadas.

# COMMAND ----------

dbutils.widgets.text("catalogo", "pubsdb_dev")
dbutils.widgets.dropdown("recalcular_tudo", "nao", ["nao", "sim"])
CAT = dbutils.widgets.get("catalogo")
TUDO = dbutils.widgets.get("recalcular_tudo") == "sim"
spark.sql(f"USE CATALOG `{CAT}`")

# COMMAND ----------

DIMENSOES = {
    "dim_cliente": ("Clientes, sem dados pessoais",
        "SELECT customer_id, company_name AS cliente, city AS cidade, coalesce(region, 'n/d') AS regiao, country AS pais FROM silver.nw_customers"),
    "dim_produto": ("Produtos com categoria e fornecedor",
        """SELECT p.product_id, p.product_name AS produto, c.category_name AS categoria, s.company_name AS fornecedor,
                  p.unit_price AS preco_atual, p.units_in_stock AS stock, p.discontinued AS descontinuado
           FROM silver.nw_products p LEFT JOIN silver.nw_categories c ON c.category_id = p.category_id
           LEFT JOIN silver.nw_suppliers s ON s.supplier_id = p.supplier_id"""),
    "dim_vendedor": ("Vendedores. Sem data de nascimento, morada ou telefone",
        "SELECT employee_id, concat(first_name, ' ', last_name) AS vendedor, title AS cargo, country AS pais FROM silver.nw_employees"),
    "dim_transportadora": ("Transportadoras", "SELECT shipper_id, company_name AS transportadora FROM silver.nw_shippers"),
    "dim_data": ("Calendário",
        """SELECT d AS data, year(d) AS ano, quarter(d) AS trimestre, month(d) AS mes, date_format(d, 'yyyy-MM') AS ano_mes
           FROM (SELECT explode(sequence(DATE '1992-01-01', DATE '1998-12-31')) AS d)"""),
    "dim_livro": ("Livros da editora (pubs)",
        """SELECT t.title_id, t.title AS livro, t.type AS tipo, p.pub_name AS editora, t.price AS preco_atual, t.ytd_sales AS vendas_ano
           FROM silver.pubs_titles t LEFT JOIN silver.pubs_publishers p ON p.pub_id = t.pub_id"""),
    "dim_loja": ("Lojas que vendem livros (pubs)", "SELECT stor_id, stor_name AS loja, city AS cidade, state AS estado FROM silver.pubs_stores"),
    "fct_vendas_livros": ("Vendas de livros, ao preço de tabela",
        """SELECT s.stor_id, s.ord_num, s.title_id, CAST(s.ord_date AS DATE) AS data, CAST(s.qty AS INT) AS quantidade,
                  CAST(s.qty * t.price AS DECIMAL(19,4)) AS valor
           FROM silver.pubs_sales s JOIN silver.pubs_titles t ON t.title_id = s.title_id"""),
}
for nome, (comentario, sql) in DIMENSOES.items():
    spark.sql(f"CREATE OR REPLACE TABLE gold.{nome} COMMENT '{comentario}' AS {sql}")
    print("ok", nome)

# COMMAND ----------

SQL_FACTOS = """
SELECT d.order_id, d.product_id, o.customer_id, o.employee_id, o.ship_via AS shipper_id,
       CAST(o.order_date AS DATE) AS data_encomenda, CAST(o.shipped_date AS DATE) AS data_expedicao,
       CAST(d.quantity AS INT) AS quantidade, d.unit_price AS preco_unitario,
       CAST(round(d.discount, 2) AS DECIMAL(4,2)) AS desconto,
       CAST(d.unit_price * d.quantity AS DECIMAL(19,4)) AS valor_bruto,
       silver.valor_linha(d.unit_price, d.quantity, d.discount) AS valor_liquido
FROM silver.nw_order_details d JOIN silver.nw_orders o ON o.order_id = d.order_id
"""
FONTES = ["silver.nw_order_details", "silver.nw_orders"]
LIMITE = 5000   # acima disto, recalcular tudo fica mais barato do que uma lista gigante


def versao_atual(tabela):
    return spark.sql(f"DESCRIBE HISTORY {tabela} LIMIT 1").first()["version"]


def encomendas_alteradas():
    """Pergunta ao CDF que encomendas mudaram. None = não dá para saber, recalcula tudo."""
    if TUDO or not spark.catalog.tableExists("gold.fct_vendas"):
        return None
    ids = set()
    for f in FONTES:
        r = spark.sql(f"SELECT max(versao) FROM controlo.marcas_cdf WHERE destino = 'gold.fct_vendas' AND origem = '{f}'").first()[0]
        if r is None or r > versoes[f]:   # primeira vez, ou a Silver foi recriada
            return None
        if r < versoes[f]:
            try:
                ids |= {x[0] for x in spark.sql(f"SELECT DISTINCT order_id FROM table_changes('{f}', {r + 1}, {versoes[f]})").collect()}
            except Exception as e:   # o histórico do CDF já foi limpo pelo VACUUM
                print(f"CDF indisponível em {f}: {str(e)[:120]}")
                return None
    return ids if len(ids) <= LIMITE else None


versoes = {f: versao_atual(f) for f in FONTES}   # lidas antes, para não saltar nada
ids = encomendas_alteradas()
if ids is None:
    spark.sql(f"CREATE OR REPLACE TABLE gold.fct_vendas COMMENT 'Uma linha por produto em cada encomenda' AS {SQL_FACTOS}")
    print("fct_vendas: recalculada por completo")
elif ids:
    lista = ", ".join(str(i) for i in sorted(ids))
    # Troca, numa só operação atómica, todas as linhas destas encomendas. As apagadas desaparecem.
    spark.sql(f"INSERT INTO gold.fct_vendas REPLACE WHERE order_id IN ({lista}) SELECT * FROM ({SQL_FACTOS}) WHERE order_id IN ({lista})")
    print(f"fct_vendas: {len(ids)} encomendas recalculadas")
else:
    print("fct_vendas: nada mudou")

for f, v in versoes.items():
    spark.sql(f"INSERT INTO controlo.marcas_cdf VALUES ('gold.fct_vendas', '{f}', {v}, current_timestamp())")

# COMMAND ----------

# O que o CDF vê: a linha antes e depois da mudança
display(spark.sql(f"SELECT _change_type, _commit_version, product_id, product_name, unit_price FROM table_changes('silver.nw_products', {max(versao_atual('silver.nw_products') - 1, 0)}) WHERE product_id = 1"))
