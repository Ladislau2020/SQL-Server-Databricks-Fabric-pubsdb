# Arquitetura e decisões

## Como levar dados de um SQL Server local para o Databricks

O serverless corre na rede da Databricks e não vê a tua máquina. Há várias pontes:

| Opção | Quem inicia a ligação | Custo | Quando usar |
|---|---|---|---|
| **Extrator próprio para um volume** (este projeto) | A tua máquina, por HTTPS | Quase zero | Poucas tabelas, pouco orçamento, ou aprender como funciona |
| **Azure Data Factory com self-hosted integration runtime** | O runtime, na tua rede | Baixo, por atividade | O padrão mais comum em empresas Azure sem ExpressRoute |
| **Lakeflow Connect** | O Databricks | Médio a alto | Já existe ExpressRoute ou VPN. A versão com gateway corre sem parar, com 8 núcleos ou mais |
| **Lakehouse Federation** | O Databricks | Por consulta | Já existe rede privada e queres consultar sem copiar |
| **Fabric Mirroring do SQL Server 2025** | O gateway do Fabric | Capacidade Fabric | O destino principal é o Fabric e não o Databricks |

O *on-premises data gateway* é do Power BI, do Fabric e da Power Platform. O Databricks não se liga através dele. O equivalente para o Data Factory é o *self-hosted integration runtime*: são programas diferentes.

## Decisões

| # | Decisão | Porquê | O que perdemos |
|---|---|---|---|
| 1 | Extrator próprio em vez de conector gerido | Funciona com SQL Express e sem rede privada | Manutenção nossa. Numa empresa, compara primeiro com o Data Factory |
| 2 | Change Tracking por omissão, CDC como opção | A edição Express não tem CDC | Valores intermédios |
| 3 | Bronze só acrescenta | Permite refazer a Silver sem voltar à origem | Mais armazenamento |
| 4 | Tudo na mesma transação *snapshot* | As 22 tabelas e as procedures são da mesma fotografia | Usa a tempdb durante a extração |
| 5 | Replicar a conta em `REAL` | A paridade tem de ser exata | Uma fórmula menos elegante, documentada num só sítio |
| 6 | Primeiro igual, depois corrigir | Separa erros de migração de decisões de negócio | Os erros antigos ficam mais algum tempo |
| 7 | Dados pessoais param na Silver | As permissões do Unity Catalog não passam para o Fabric | Quem precisar deles pede acesso à vista protegida |
| 8 | Prefixos `nw_` e `pubs_` | `Employees` e `employee` são tabelas diferentes, e o Unity Catalog não distingue maiúsculas | Nomes mais compridos |

## Limites a conhecer

- **Colunas renomeadas na origem** chegam como coluna nova. Revê o contrato quando o ERP mudar.
- **Fusos:** o SQL Server não guarda o fuso. O extrator assume UTC, para a data nunca mudar de dia.
- **Volume:** o extrator guarda as alterações em memória. Para milhões de linhas por dia, usa o Data Factory ou o Lakeflow Connect.
