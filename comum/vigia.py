"""Decide se está tudo bem. Um job que falha avisa; um job que nunca arranca não avisa ninguém. O vigia apanha os dois casos."""


def avaliar(horas, paridade_ok, limite=26):
    """Devolve (tudo_bem, mensagem). horas = idade do último lote comparado; None = nunca houve nenhum."""
    if horas is None:
        return False, "Ainda não há nenhum lote validado."
    if horas > limite:
        return False, f"Sem dados novos há {horas} horas (limite: {limite}). A máquina do SQL Server está ligada? O runtime do Data Factory está online?"
    if not paridade_ok:
        return False, f"O último lote chegou há {horas} horas, mas a paridade falhou. Não uses os relatórios até estar resolvido."
    return True, f"Tudo certo. Último lote há {horas} horas, com paridade total."


def cartao_teams(tudo_bem, mensagem, ambiente):
    """Mensagem no formato que um fluxo do Teams aceita (Adaptive Card)."""
    return {"type": "message", "attachments": [{
        "contentType": "application/vnd.microsoft.card.adaptive",
        "content": {"$schema": "http://adaptivecards.io/schemas/adaptive-card.json", "type": "AdaptiveCard", "version": "1.4", "body": [
            {"type": "TextBlock", "weight": "Bolder", "size": "Medium", "color": "Good" if tudo_bem else "Attention",
             "text": f"pubsdb {ambiente}: {'OK' if tudo_bem else 'PRECISA DE ATENÇÃO'}"},
            {"type": "TextBlock", "wrap": True, "text": mensagem}]}}]}
