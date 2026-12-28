"""Põe qualquer resultado no mesmo formato comprido: (caso, chave, metrica, valor). Assim tudo se compara da mesma maneira."""
from collections import Counter
from datetime import date, datetime
from decimal import Decimal


def _texto(v):
    if v is None:
        return "NULL"
    if isinstance(v, (datetime, date)):
        return v.strftime("%Y-%m-%d")
    return str(v).rstrip()


def para_longo(caso, linhas, chave, metricas):
    if not metricas:   # sem números para comparar, conta-se quantas vezes aparece cada linha
        contagem = Counter("|".join(_texto(linha[i]) for i in chave) for linha in linhas)
        return [(caso, k, "linhas", Decimal(n)) for k, n in contagem.items()]
    saida = []
    for linha in linhas:
        k = "|".join(_texto(linha[i]) for i in chave)
        for i in metricas:
            v = linha[i]
            saida.append((caso, k, f"m{i}", None if v is None else Decimal(str(v)).quantize(Decimal("0.0001"))))
    return saida


def comparar(origem, destino, tolerancia=0):
    """Devolve as diferenças entre dois resultados compridos."""
    a, b = ({(k, m): v for _, k, m, v in x} for x in (origem, destino))
    if len(a) != len(origem) or len(b) != len(destino):
        raise ValueError("A chave do caso não é única: revê as posições em contrato.yml")
    dif = []
    for c in sorted(set(a) | set(b)):
        falta = c not in a or c not in b
        x, y = a.get(c), b.get(c)
        igual = not falta and (x == y or (None not in (x, y) and abs(x - y) <= Decimal(str(tolerancia))))
        if not igual:
            dif.append((c[0], c[1], "em falta" if c not in a else x, "em falta" if c not in b else y))
    return dif
