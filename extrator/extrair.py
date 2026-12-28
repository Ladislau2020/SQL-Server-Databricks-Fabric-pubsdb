"""Extrator: lê o SQL Server da tua máquina e envia só o que mudou para um volume do Unity Catalog.

A ligação sai sempre da tua máquina para o Azure (HTTPS). Não abre portas, não precisa de VPN nem de gateway.

    python extrair.py                        # incremental com Change Tracking (a 1.ª vez copia tudo)
    python extrair.py --modo cdc --servidor localhost\\DEV2025
    python extrair.py --completo             # volta a copiar tudo
    python extrair.py --sem-enviar           # só escreve os ficheiros em extrator/saida
"""
import argparse
import io
import json
import sys
from datetime import datetime, timezone
from decimal import Decimal
from pathlib import Path

AQUI = Path(__file__).resolve().parent
sys.path.insert(0, str(AQUI.parent))

from comum.contrato import ler_contrato  # noqa: E402
from comum.paridade import para_longo  # noqa: E402


# ---------- SQL (funções puras, com testes) ----------

def coluna_sql(nome, tipo, alias):
    """ntext e text são tipos antigos: convertem-se logo à saída."""
    ref = f"{alias}.[{nome}]"
    if tipo == "ntext":
        return f"CAST({ref} AS NVARCHAR(MAX)) AS [{nome}]"
    if tipo == "text":
        return f"CAST({ref} AS VARCHAR(MAX)) AS [{nome}]"
    return f"{ref} AS [{nome}]"


def sql_completo(tabela, colunas, seq):
    return (f"SELECT 'S' AS _op, '{seq}' AS _seq, {', '.join(coluna_sql(n, t, 't') for n, t in colunas)} "
            f"FROM dbo.[{tabela}] AS t")


def sql_ct(tabela, chaves, colunas, desde, ate):
    """Uma linha por chave alterada, com o valor atual. Se a linha já não existe, conta como apagada."""
    cols = ", ".join(coluna_sql(n, t, "ct" if n in chaves else "t") for n, t in colunas)
    juncao = " AND ".join(f"t.[{k}] = ct.[{k}]" for k in chaves)
    return (f"SELECT CASE WHEN t.[{chaves[0]}] IS NULL THEN 'D' ELSE ct.SYS_CHANGE_OPERATION END AS _op, "
            f"RIGHT(REPLICATE('0', 20) + CAST(ct.SYS_CHANGE_VERSION AS VARCHAR(20)), 20) AS _seq, {cols} "
            f"FROM CHANGETABLE(CHANGES dbo.[{tabela}], {int(desde)}) AS ct "
            f"LEFT JOIN dbo.[{tabela}] AS t ON {juncao} "
            f"WHERE ct.SYS_CHANGE_VERSION <= {int(ate)}")


def sql_cdc(captura, colunas, desde, ate):
    """Todas as alterações, incluindo as intermédias. desde e ate são LSN em hexadecimal (0x...)."""
    cols = ", ".join(coluna_sql(n, t, "c") for n, t in colunas)
    return (f"SELECT CASE c.__$operation WHEN 1 THEN 'D' WHEN 2 THEN 'I' ELSE 'U' END AS _op, "
            f"CONVERT(VARCHAR(22), c.__$start_lsn, 1) + CONVERT(VARCHAR(22), c.__$seqval, 1) "
            f"+ CAST(c.__$operation AS CHAR(1)) AS _seq, {cols} "
            f"FROM cdc.fn_cdc_get_all_changes_{captura}(sys.fn_cdc_increment_lsn({desde}), {ate}, N'all') AS c")


def tipo_arrow(tipo, precisao, escala):
    import pyarrow as pa
    fixos = {"int": pa.int32(), "smallint": pa.int16(), "tinyint": pa.int16(), "bigint": pa.int64(), "bit": pa.bool_(),
             "real": pa.float32(), "float": pa.float64(), "money": pa.decimal128(19, 4), "smallmoney": pa.decimal128(10, 4),
             "datetime": pa.timestamp("us", tz="UTC"), "date": pa.date32()}
    if tipo in ("decimal", "numeric"):
        return pa.decimal128(precisao, escala)
    return fixos.get(tipo, pa.string())


def para_parquet(linhas, colunas, tipos, lote, modo):
    """colunas: [(nome, tipo)]. As linhas trazem _op e _seq nas duas primeiras posições."""
    import pyarrow as pa
    import pyarrow.parquet as pq
    campos = {"_op": pa.array([r[0] for r in linhas], pa.string()), "_seq": pa.array([r[1] for r in linhas], pa.string())}
    for i, (nome, _) in enumerate(colunas, start=2):
        t = tipos[nome]
        campos[nome] = pa.array([_valor(r[i], t) for r in linhas], t)
    n = len(linhas)
    campos["_lote"] = pa.array([lote] * n, pa.string())
    campos["_modo"] = pa.array([modo] * n, pa.string())
    campos["_extraido_em"] = pa.array([datetime.now(timezone.utc)] * n, pa.timestamp("us", tz="UTC"))
    buf = io.BytesIO()
    pq.write_table(pa.table(campos), buf)
    return buf.getvalue()


def _valor(v, tipo):
    import pyarrow as pa
    if v is not None and pa.types.is_decimal(tipo):
        return Decimal(v).quantize(Decimal(1).scaleb(-tipo.scale))
    # O SQL Server não guarda o fuso. Assumimos UTC para a data nunca mudar de dia.
    if isinstance(v, datetime) and v.tzinfo is None and pa.types.is_timestamp(tipo):
        return v.replace(tzinfo=timezone.utc)
    return v


# ---------- SQL Server ----------

def ligar(servidor, base):
    import pyodbc
    # Autenticação do Windows: não há palavra-passe em lado nenhum.
    return pyodbc.connect(f"DRIVER={{ODBC Driver 18 for SQL Server}};SERVER={servidor};DATABASE={base};"
                          "Trusted_Connection=yes;Encrypt=yes;TrustServerCertificate=yes;ApplicationIntent=ReadOnly",
                          autocommit=False)


def um(cur, sql):
    return cur.execute(sql).fetchone()[0]


def extrair(cur, contrato, modo, marcas, lote, completo=False):
    """Devolve ({nome_ficheiro: bytes}, novas_marcas, resumo)."""
    if modo == "ct":
        ate = um(cur, "SELECT CHANGE_TRACKING_CURRENT_VERSION()")
        if ate is None:
            raise SystemExit("O Change Tracking não está ativo. Corre origem-sql/01_change_tracking.sql.")
        seq = f"{ate:020d}"
    else:
        if not um(cur, "SELECT is_cdc_enabled FROM sys.databases WHERE database_id = DB_ID()"):
            raise SystemExit("O CDC não está ativo. Corre origem-sql/02_cdc.sql (não funciona na edição Express).")
        ate = um(cur, "SELECT CONVERT(VARCHAR(22), sys.fn_cdc_get_max_lsn(), 1)")
        if ate is None:
            raise SystemExit("O CDC ainda não capturou nada. Confirma que o SQL Server Agent está ligado.")
        seq = ate

    ficheiros, novas, resumo = {}, {}, []
    for t in contrato["tabelas"]:
        origem, destino, chaves = t["origem"], t["destino"], t["chaves"]
        meta = cur.execute("SELECT COLUMN_NAME, DATA_TYPE, NUMERIC_PRECISION, NUMERIC_SCALE FROM INFORMATION_SCHEMA.COLUMNS "
                           "WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = ? ORDER BY ORDINAL_POSITION", origem).fetchall()
        colunas = [(m[0], m[1]) for m in meta if m[0] not in t["excluir"]]
        if not colunas:
            raise SystemExit(f"A tabela dbo.[{origem}] está no contrato mas não existe na base de dados.")
        tipos = {m[0]: tipo_arrow(m[1], m[2], m[3]) for m in meta}
        desde = None if completo or not chaves else marcas.get(destino)

        if desde is not None and modo == "ct":
            minima = um(cur, f"SELECT CHANGE_TRACKING_MIN_VALID_VERSION(OBJECT_ID(N'dbo.[{origem}]'))")
            if minima is None or minima > int(desde):
                print(f"AVISO {origem}: o histórico de alterações já foi limpo. Faço uma cópia completa.")
                desde = None
        if desde is not None and modo == "cdc":
            if um(cur, f"SELECT CASE WHEN sys.fn_cdc_get_min_lsn('{destino}') > sys.fn_cdc_increment_lsn({desde}) THEN 1 ELSE 0 END"):
                print(f"AVISO {origem}: o histórico de alterações já foi limpo. Faço uma cópia completa.")
                desde = None

        if desde is None:
            tipo, sql = "S", sql_completo(origem, colunas, seq)
        elif str(desde) == str(ate):
            tipo, sql = "C", None
        elif modo == "ct":
            tipo, sql = "C", sql_ct(origem, chaves, colunas, desde, ate)
        else:
            tipo, sql = "C", sql_cdc(destino, colunas, desde, ate)

        linhas = cur.execute(sql).fetchall() if sql else []
        if linhas:
            ficheiros[f"{destino}/{lote}_{tipo}.parquet"] = para_parquet(linhas, colunas, tipos, lote, modo)
        elif tipo == "S":
            print(f"AVISO {origem}: a tabela está vazia. Não envio nada e a Silver mantém o que tinha.")
        novas[destino] = str(ate)
        resumo.append((destino, tipo, len(linhas)))
    return ficheiros, novas, resumo


def extrair_paridade(cur, contrato, lote):
    """Corre as procedures no SQL Server, na mesma transação dos dados. É a verdade com que o Databricks se compara."""
    import pyarrow as pa
    import pyarrow.parquet as pq
    longo = []
    for c in contrato["paridade"]:
        longo += para_longo(c["caso"], cur.execute("SET NOCOUNT ON; " + c["origem"]).fetchall(), c["chave"], c["metricas"])
    tabela = pa.table({"caso": [r[0] for r in longo], "chave": [r[1] for r in longo], "metrica": [r[2] for r in longo],
                       "valor": pa.array([r[3] for r in longo], pa.decimal128(38, 4)), "_lote": [lote] * len(longo)})
    buf = io.BytesIO()
    pq.write_table(tabela, buf)
    return buf.getvalue(), len(longo)


# ---------- Programa ----------

def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--servidor", default=r"localhost\SQLEXPRESS")
    p.add_argument("--base", default="pubsdb")
    p.add_argument("--modo", choices=["ct", "cdc"], default="ct")
    p.add_argument("--volume", default="/Volumes/pubsdb_dev/bronze/landing")
    p.add_argument("--perfil", default="DEFAULT", help="perfil da CLI do Databricks")
    p.add_argument("--completo", action="store_true")
    p.add_argument("--sem-enviar", action="store_true")
    a = p.parse_args()

    contrato = ler_contrato()
    lote = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    # O estado é por servidor, modo e volume: dev e prod, ou CT e CDC, nunca se misturam.
    nome = "".join(c if c.isalnum() else "_" for c in f"{a.servidor}_{a.base}_{a.modo}_{a.volume}")
    ficheiro_estado = AQUI / f"estado_{nome}.json"
    marcas = json.loads(ficheiro_estado.read_text()) if ficheiro_estado.exists() else {}

    con = ligar(a.servidor, a.base)
    cur = con.cursor()
    # Tudo na mesma fotografia: 22 tabelas e as procedures, coerentes entre si, sem bloquear quem trabalha.
    cur.execute("SET TRANSACTION ISOLATION LEVEL SNAPSHOT")
    con.commit()
    ficheiros, novas, resumo = extrair(cur, contrato, a.modo, marcas, lote, a.completo)
    ficheiros[f"paridade/{lote}.parquet"], n = extrair_paridade(cur, contrato, lote)
    con.rollback()

    for destino, tipo, linhas in resumo:
        if linhas:
            print(f"{destino:<26}{'completa' if tipo == 'S' else 'alterações':<12}{linhas:>7} linhas")
    print(f"{'paridade':<38}{n:>7} valores")

    if a.sem_enviar:
        for f, b in ficheiros.items():
            destino = AQUI / "saida" / f
            destino.parent.mkdir(parents=True, exist_ok=True)
            destino.write_bytes(b)
        print(f"Ficheiros em {AQUI / 'saida'}. O estado não mudou.")
        return

    from databricks.sdk import WorkspaceClient
    w = WorkspaceClient(profile=a.perfil)
    for f, b in ficheiros.items():
        w.files.upload(f"{a.volume}/{f}", io.BytesIO(b), overwrite=True)
    # Só avançamos a marca depois de tudo enviado. Se falhar a meio, a próxima execução repete, sem perder nada.
    ficheiro_estado.write_text(json.dumps(novas, indent=2))
    print(f"Lote {lote} enviado: {len(ficheiros)} ficheiros, {sum(map(len, ficheiros.values())) / 1024:.0f} KB")


if __name__ == "__main__":
    main()
