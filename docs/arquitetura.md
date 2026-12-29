# Arquitetura e decisões

## Como levar dados de um SQL Server local para o Databricks

O serverless corre na rede da Databricks e não vê a tua máquina. Há várias pontes:

| Opção | Quem inicia a ligação | Custo | Quando usar |
|---|---|---|---|
| **Azure Data Factory com self-hosted integration runtime** (este projeto) | O runtime, na tua rede, por HTTPS | Baixo, por execução | Empresas com Azure e bases de dados locais |
| **Extrator próprio para um volume** (alternativa no repositório) | A tua máquina, por HTTPS | Quase zero | Poucas tabelas, pouco orçamento, ou CDC |
| **Lakeflow Connect** | O Databricks | Médio a alto | Já existe ExpressRoute ou VPN. Na versão clássica, o gateway de ingestão corre sem parar |
| **Lakehouse Federation** | O Databricks | Por consulta | Já existe rede privada e queres consultar sem copiar |
| **Fabric Mirroring do SQL Server 2025** | O gateway do Fabric | Capacidade Fabric | O destino principal é o Fabric e não o Databricks |

O *on-premises data gateway* é do Power BI, do Fabric e da Power Platform. O Databricks não se liga através dele. O equivalente para o Data Factory é o *self-hosted integration runtime*: são programas diferentes.

## Decisões

| # | Decisão | Porquê | O que perdemos |
|---|---|---|---|
| 1 | Data Factory guiado por metadados | Uma só pipeline para 22 tabelas. Uma tabela nova é uma linha, não uma pipeline | A lógica está em T-SQL, no esquema `ctl` da origem. Precisa de acordo com quem gere o ERP |
| 2 | Change Tracking por omissão, CDC como opção | A edição Express não tem CDC | Valores intermédios |
| 3 | Bronze só acrescenta | Permite refazer a Silver sem voltar à origem | Mais armazenamento |
| 4 | As alterações param todas na mesma versão | O lote é coerente mesmo com cópias em paralelo | As procedures correm uns minutos depois. Se alguém gravar nesse intervalo, a paridade pode falhar uma vez e passar na seguinte |
| 5 | Replicar a conta em `REAL` | A paridade tem de ser exata | Uma fórmula menos elegante, documentada num só sítio |
| 6 | Primeiro igual, depois corrigir | Separa erros de migração de decisões de negócio | Os erros antigos ficam mais algum tempo |
| 7 | Dados pessoais param na Silver | As permissões do Unity Catalog não passam para o Fabric | Quem precisar deles pede acesso à vista protegida |
| 8 | Prefixos `nw_` e `pubs_` | `Employees` e `employee` são tabelas diferentes, e o Unity Catalog não distingue maiúsculas | Nomes mais compridos |
| 9 | Key Vault para o Data Factory, *secrets* do Databricks para os notebooks | Cada serviço só chega aos seus segredos | Dois sítios para gerir |
| 10 | Vigia separado do job principal | Um job que nunca arranca não falha, por isso não avisa | Mais uma execução pequena por dia |

## Limites a conhecer

- **Colunas renomeadas na origem** chegam como coluna nova. Revê o contrato quando o ERP mudar.
- **Fusos:** o SQL Server não guarda o fuso. O extrator assume UTC, para a data nunca mudar de dia.
- **Volume:** o extrator Python guarda as alterações em memória. Para muitos dados, usa o Data Factory.
- **CDC:** o caminho do Data Factory usa Change Tracking. Para CDC, usa o extrator Python.
