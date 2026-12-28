"""Lê o contrato de dados. Usado pelo extrator (na tua máquina) e pelos notebooks (no Databricks)."""
import re
from pathlib import Path

import yaml

CAMINHO = Path(__file__).resolve().parent.parent / "config" / "contrato.yml"


def ler_contrato(caminho=CAMINHO):
    with open(caminho, encoding="utf-8") as f:
        return yaml.safe_load(f)


def snake(nome):
    """OrderID -> order_id, ShipVia -> ship_via, au_lname -> au_lname"""
    nome = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", nome)
    return re.sub(r"[^0-9a-zA-Z]+", "_", nome).lower()
