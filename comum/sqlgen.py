"""Gera o SQL da Silver. Funções sem ligação a nada, para poderem ser testadas sem Databricks."""
from .contrato import snake

META = ["_op", "_seq", "_lote", "_modo", "_extraido_em"]


def sql_origem_silver(bronze, chaves, colunas, lote):
    """Última versão de cada chave num lote, com os nomes em snake_case e os textos sem espaços no fim."""
    selecao = ", ".join(f"{'rtrim(' + c + ')' if texto else c} AS {snake(c)}" for c, texto in colunas)
    assinatura = ", ".join(f"coalesce(CAST({'rtrim(' + c + ')' if texto else c} AS STRING), '~')" for c, texto in colunas)
    particao = ", ".join(chaves)
    return (f"SELECT {selecao}, md5(concat_ws('|', {assinatura})) AS _hash, _op, _seq, _lote FROM ("
            f"SELECT *, row_number() OVER (PARTITION BY {particao} ORDER BY _seq DESC) AS _n "
            f"FROM {bronze} WHERE _lote = '{lote}') AS x WHERE _n = 1")


def sql_merge_silver(destino, origem, chaves, colunas, completo):
    """MERGE para a Silver. Num lote completo (snapshot), o que não veio foi apagado na origem."""
    ks = [snake(k) for k in chaves]
    cs = [snake(c) for c, _ in colunas] + ["_hash", "_seq", "_lote"]
    juncao = " AND ".join(f"t.{k} = s.{k}" for k in ks)
    atualizar = ", ".join(f"{c} = s.{c}" for c in cs)
    sql = (f"MERGE INTO {destino} AS t USING ({origem}) AS s ON {juncao} "
           f"WHEN MATCHED AND s._op = 'D' THEN DELETE "
           f"WHEN MATCHED AND t._hash <> s._hash THEN UPDATE SET {atualizar} "
           f"WHEN NOT MATCHED AND s._op <> 'D' THEN INSERT ({', '.join(cs)}) VALUES ({', '.join('s.' + c for c in cs)})")
    return sql + (" WHEN NOT MATCHED BY SOURCE THEN DELETE" if completo else "")
