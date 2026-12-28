# Change Tracking, CDC e CDF

Três siglas parecidas, em dois sítios diferentes.

| | Change Tracking (CT) | Change Data Capture (CDC) | Change Data Feed (CDF) |
|---|---|---|---|
| **Onde vive** | SQL Server | SQL Server | Tabelas Delta, no Databricks |
| **Responde a** | Que linhas mudaram? | O que mudou, passo a passo? | O que mudou nesta tabela Delta? |
| **Valores intermédios** | Não | Sim | Sim, um por cada *commit* |
| **Valor antes da mudança** | Não | Sim, se pedires | Sim (`update_preimage`) |
| **Precisa de chave primária** | Sim | Não | Não |
| **Edição Express** | Sim | **Não** | — |
| **SQL Server Agent** | Não | Sim | — |
| **Peso na origem** | Baixo | Maior: lê o log e guarda cópias | — |
| **Neste projeto** | Origem → Bronze | Origem → Bronze, com `--modo cdc` | Silver → Gold |

**CT e CDC trazem as mudanças até ao Databricks. O CDF faz com que continuem a circular lá dentro**, sem recalcular tudo.

## A experiência do preço

O produto 1 passa de 18 para 19 e depois para 20, entre duas extrações.

| | O que chega à Bronze |
|---|---|
| CT | Uma linha: `U`, 20,00 |
| CDC | Duas linhas: `U`, 19,00 e `U`, 20,00 |
| CDF da Silver | `update_preimage` 18,00 e `update_postimage` 20,00 |

Na Silver, CT e CDC acabam iguais: 20,00. A diferença só interessa se o negócio precisar do caminho, por exemplo em auditoria.

## O que corre mal na vida real

- **Ficar para trás.** O CT guarda 14 dias neste projeto e o CDC guarda 3 por omissão. Se o extrator parar mais tempo, faz uma cópia completa e avisa.
- **CDF e VACUUM.** O histórico do CDF também é limpo. A Gold deteta-o e recalcula tudo.
- **Datas de modificação não chegam.** Uma carga com `WHERE ModificadoEm > ...` nunca vê os deletes.
