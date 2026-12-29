"""Testes que correm sem SQL Server, sem Databricks e sem Fabric."""
import io
import json
import re
from datetime import datetime
from decimal import Decimal
from pathlib import Path

import duckdb
import pyarrow.parquet as pq
import pytest
import sqlglot
import yaml

from comum.contrato import ler_contrato, snake
from comum.paridade import comparar, para_longo
from comum.sqlgen import sql_merge_silver, sql_origem_silver
from comum.vigia import avaliar, cartao_teams
from extrator.extrair import extrair, para_parquet, sql_cdc, sql_ct, tipo_arrow

RAIZ = Path(__file__).resolve().parent.parent


# ---------- Contrato ----------

def test_contrato_sem_repetidos():
    c = ler_contrato()
    destinos = [t["destino"] for t in c["tabelas"]]
    assert len(destinos) == len(set(destinos)) == 22
    # O Unity Catalog não distingue maiúsculas: Employees e employee têm de ter nomes diferentes
    assert len({d.lower() for d in destinos}) == 22
    casos = [p["caso"] for p in c["paridade"]]
    assert len(casos) == len(set(casos))


def test_captura_cdc_igual_ao_contrato():
    sql = (RAIZ / "origem-sql" / "02_cdc.sql").read_text(encoding="utf-8")
    for t in ler_contrato()["tabelas"]:
        assert (f"(N'{t['origem']}', N'{t['destino']}')" in sql) == bool(t["chaves"])


def test_todas_as_procedures_tem_teste_e_funcao():
    funcoes = (RAIZ / "notebooks" / "04_procedures.sql").read_text(encoding="utf-8")
    destinos = " ".join(p["destino"] for p in ler_contrato()["paridade"])
    nomes = ["byroyalty", "cust_order_hist", "cust_orders_detail", "cust_orders_orders", "employee_sales_by_country", "sales_by_year",
             "sales_by_category", "ten_most_expensive_products", "reptq1", "reptq2", "reptq3"]
    for n in nomes:
        assert f"FUNCTION gold.{n}(" in funcoes and f"gold.{n}(" in destinos


def test_snake():
    assert [snake(x) for x in ("OrderID", "ShipVia", "au_lname", "UnitsInStock", "PhotoPath")] == \
        ["order_id", "ship_via", "au_lname", "units_in_stock", "photo_path"]


def test_yaml_da_semantic_view():
    pasta = RAIZ / "fabric" / "semantic-view" / "vendas"
    s, m = (yaml.safe_load((pasta / f).read_text(encoding="utf-8")) for f in ("schema.yaml", "metrics.yaml"))
    nomes = {d["name"] for d in s["datasets"]}
    assert all(r["from"] in nomes and r["to"] in nomes for r in s["relationships"])
    assert not {x["name"].lower() for x in m["metrics"]} & {n.lower() for n in nomes}


# ---------- Extrator ----------

def test_sql_ct_trata_chave_composta_e_espacos_no_nome():
    q = sql_ct("Order Details", ["OrderID", "ProductID"], [("OrderID", "int"), ("ProductID", "int"), ("UnitPrice", "money")], 3, 9)
    assert "ct.[OrderID] AS [OrderID]" in q and "t.[UnitPrice] AS [UnitPrice]" in q
    assert "t.[OrderID] = ct.[OrderID] AND t.[ProductID] = ct.[ProductID]" in q and "<= 9" in q


def test_sql_cdc_usa_a_captura():
    q = sql_cdc("nw_orders", [("OrderID", "int")], "0x01", "0x02")
    assert "fn_cdc_get_all_changes_nw_orders(sys.fn_cdc_increment_lsn(0x01), 0x02, N'all')" in q


def test_parquet_guarda_os_tipos():
    tipos = {"preco": tipo_arrow("money", 19, 4), "desconto": tipo_arrow("real", 24, None), "dia": tipo_arrow("datetime", None, None)}
    b = para_parquet([("I", "1", Decimal("18"), 0.05, datetime(1998, 5, 7))], [(k, "") for k in tipos], tipos, "L1", "ct")
    t = pq.read_table(io.BytesIO(b))
    assert t["preco"][0].as_py() == Decimal("18.0000") and str(t.schema.field("desconto").type) == "float"
    assert t["dia"][0].as_py().date().isoformat() == "1998-05-07" and t["_lote"][0].as_py() == "L1"


class CursorFalso:
    """Um SQL Server a fingir, com uma tabela, para testar as decisões do extrator."""
    def __init__(self, atual, minima):
        self.atual, self.minima, self.pedidos = atual, minima, []

    def execute(self, sql, *_):
        self.pedidos.append(sql)
        if "INFORMATION_SCHEMA" in sql:
            self.r = [("ID", "int", 10, 0)]
        elif "MIN_VALID" in sql:
            self.r = [(self.minima,)]
        elif "CURRENT_VERSION" in sql:
            self.r = [(self.atual,)]
        else:
            self.r = [("S" if "'S' AS _op" in sql else "U", "1", 7)]
        return self

    def fetchall(self):
        return self.r

    def fetchone(self):
        return self.r[0]


@pytest.mark.parametrize("marca, minima, esperado", [
    (None, 0, "S"),   # primeira vez
    ("5", 0, "C"),    # há alterações
    ("9", 0, None),   # nada de novo: nem pergunta, nem envia
    ("5", 7, "S"),    # ficámos para trás da retenção: cópia completa
])
def test_decisao_completa_ou_incremental(marca, minima, esperado):
    contrato = {"tabelas": [{"origem": "T", "destino": "t", "chaves": ["ID"], "excluir": []}]}
    f, novas, _ = extrair(CursorFalso(9, minima), contrato, "ct", {"t": marca} if marca else {}, "L")
    assert [n[-9] for n in f] == ([esperado] if esperado else [])
    assert novas == {"t": "9"}


# ---------- Silver ----------

@pytest.fixture
def db():
    c = duckdb.connect()
    c.execute("CREATE TABLE b (ID INT, Nome VARCHAR, _op VARCHAR, _seq VARCHAR, _lote VARCHAR)")
    c.execute("CREATE TABLE s (id INT, nome VARCHAR, _hash VARCHAR, _seq VARCHAR, _lote VARCHAR)")
    return c


def aplicar(db, lote, completo):
    cols = [("ID", False), ("Nome", True)]
    q = sql_merge_silver("s", sql_origem_silver("b", ["ID"], cols, lote), ["ID"], cols, completo)
    db.execute(sqlglot.transpile(q, read="databricks", write="duckdb")[0])
    return db.execute("SELECT id, nome FROM s ORDER BY id").fetchall()


def test_silver_snapshot_alteracoes_e_novo_snapshot(db):
    db.execute("INSERT INTO b VALUES (1,'Ana  ','S','1','L1'), (2,'Rui','S','1','L1'), (3,'Eva','S','1','L1')")
    assert aplicar(db, "L1", True) == [(1, "Ana"), (2, "Rui"), (3, "Eva")]   # sem os espaços do nchar
    # CDC: duas mudanças na mesma chave, um delete, e uma linha criada e apagada no mesmo lote
    db.execute("""INSERT INTO b VALUES (1,'x','U','2','L2'), (1,'Ana Maria','U','3','L2'), (2,NULL,'D','4','L2'),
                  (9,'z','I','5','L2'), (9,NULL,'D','6','L2'), (4,'Gil','I','7','L2')""")
    assert aplicar(db, "L2", False) == [(1, "Ana Maria"), (3, "Eva"), (4, "Gil")]
    assert aplicar(db, "L2", False) == [(1, "Ana Maria"), (3, "Eva"), (4, "Gil")]   # repetir não estraga nada
    db.execute("INSERT INTO b VALUES (1,'Ana Maria','S','8','L3'), (4,'Gil','S','8','L3')")
    assert aplicar(db, "L3", True) == [(1, "Ana Maria"), (4, "Gil")]   # a 3 desapareceu sem delete


# ---------- Paridade ----------

def test_paridade_apanha_um_centimo():
    a = para_longo("c", [("Chai  ", Decimal("10.00")), ("Chang", None)], [0], [1])
    b = para_longo("c", [("Chai", 10.01), ("Chang", None)], [0], [1])
    assert comparar(a, a) == []
    assert comparar(a, b) == [("Chai", "m1", Decimal("10.0000"), Decimal("10.0100"))]
    assert comparar(a, b, 0.01) == []


def test_paridade_apanha_linhas_em_falta():
    a = para_longo("c", [("x",), ("y",), ("x",)], [0], [])   # o x repete-se, como os autores em byroyalty
    assert a == [("c", "x", "linhas", Decimal(2)), ("c", "y", "linhas", Decimal(1))]
    assert comparar(a, a[:1]) == [("y", "linhas", Decimal(1), "em falta")]


# ---------- Data Factory ----------

def _sql(nome):
    return (RAIZ / "origem-sql" / nome).read_text(encoding="utf-8")


def test_tabelas_do_adf_iguais_ao_contrato():
    bloco = _sql("04_controlo_adf.sql").split("INSERT INTO ctl.tabelas (origem, destino) VALUES")[1].split("GO")[0]
    pares = set(re.findall(r"\(N'([^']+)', N'([^']+)'\)", bloco))
    assert pares == {(t["origem"], t["destino"]) for t in ler_contrato()["tabelas"]}


def test_paridade_do_adf_tem_os_mesmos_casos_metricas_e_parametros():
    proc = _sql("04_controlo_adf.sql").split("PROCEDURE ctl.usp_paridade")[1].split("\nGO")[0]
    for p in ler_contrato()["paridade"]:
        assert f"'{p['caso']}'" in proc, p["caso"]
        insert = proc.split(f"'{p['caso']}'")[1].split(";")[0]
        assert set(re.findall(r"'(m\d+|linhas)'", insert)) == ({f"m{i}" for i in p["metricas"]} or {"linhas"}), p["caso"]
        if p["origem"].startswith("EXEC"):
            assert p["origem"] in proc, p["origem"]   # a mesma chamada, com os mesmos parâmetros


def test_pipeline_so_confirma_no_fim():
    p = json.loads((RAIZ / "adf" / "pipeline.json").read_text(encoding="utf-8"))["properties"]
    ordem = {a["name"]: [d["activity"] for d in a.get("dependsOn", [])] for a in p["activities"]}
    assert ordem == {"Plano": [], "Cada tabela": ["Plano"], "Paridade": ["Cada tabela"], "Confirmar": ["Paridade"]}
    bicep = (RAIZ / "infra" / "main.bicep").read_text(encoding="utf-8")
    refs = set(re.findall(r'"referenceName": "(\w+)"', json.dumps(p)))
    assert all(f"name: '{r}'" in bicep for r in refs)


def test_nenhuma_palavra_passe_no_repositorio():
    for sql in (RAIZ / "origem-sql").glob("*.sql"):
        for valor in re.findall(r"PASSWORD\s*=\s*'([^']*)'", sql.read_text(encoding="utf-8")):
            assert valor.startswith("<"), sql.name


# ---------- Vigia ----------

@pytest.mark.parametrize("horas, paridade, certo, texto", [
    (3, True, True, "Tudo certo"), (3, False, False, "paridade falhou"),
    (40, True, False, "Sem dados novos"), (None, False, False, "Ainda não há"),
])
def test_vigia(horas, paridade, certo, texto):
    ok, msg = avaliar(horas, paridade)
    assert ok is certo and texto in msg
    json.dumps(cartao_teams(ok, msg, "dev"))
