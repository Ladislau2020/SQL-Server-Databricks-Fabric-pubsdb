# 🎯 Um número, quatro sítios: do SQL Server ao Power BI

> Uma migração completa da base de dados `pubsdb`, de um SQL Server na tua máquina até ao Azure Databricks e ao Microsoft Fabric.
> A regra do projeto: **a stored procedure, a Gold, a metric view e o relatório do Power BI têm de dar o mesmo número.**

É um laboratório para aprender a fazer, passo a passo, o que se faz numa migração a sério. Podes usá-lo, copiá-lo e adaptá-lo.

| | |
|---|---|
| **Nível** | Intermédio. Para começar do zero, faz primeiro o [Café Lusófono](https://github.com/Ladislau2020/-Cafe-Lusofono-o-primeiro-projeto-da-comunidade-Databricks-Lusofono) |
| **Precisas de** | SQL Server 2022 ou 2025 (a Express gratuita serve), SSMS, Python 3.10+, uma subscrição Azure com Databricks serverless e Data Factory, e uma capacidade Fabric F2 |
| **Custo** | Desenhado para gastar muito pouco. Lê [Custos](docs/custos.md) antes de ligares a F2 |
| **Dados** | As bases de exemplo Northwind e pubs, da Microsoft: 24 tabelas, 17 views, 11 stored procedures |

## 1. A pergunta que começa tudo

**Quanto vendemos em 1997?** A base de dados tem duas respostas:

| Quem responde | Data que usa | Vendas de 1997 |
|---|---|---|
| View `Sales by Category` | data da encomenda | **617 085,20** |
| View `Category Sales for 1997` | data de expedição | **608 846,87** |

São 8 238,33 de diferença, e as duas estão "certas". Numa empresa real, isto aparece em dois relatórios, na mesma reunião. O projeto resolve-o: migra as duas definições, prova que dão o mesmo que o original e guarda-as uma só vez, com nomes diferentes.

## 2. Arquitetura

```mermaid
flowchart LR
  subgraph L["A tua máquina"]
    SQL[("SQL Server<br/>pubsdb")] --> X["self-hosted<br/>integration runtime"]
    GW["On-premises<br/>data gateway"]
  end
  subgraph D["Azure Databricks · serverless"]
    V[/"volume landing<br/>no ADLS Gen2"/] --> B["BRONZE<br/>histórico completo"]
    B -->|MERGE| S["SILVER<br/>estado atual + CDF"]
    S -->|"só o que mudou"| G["GOLD<br/>estrela + 11 funções"]
    G --> MV["metric view"]
  end
  subgraph F["Fabric · F2 ligada só quando precisas"]
    MI["catálogo espelhado"] --> LH["lakehouse<br/>atalhos"]
    LH --> SV["semantic view"]
    MI --> SM["modelo semântico"]
    PBI["relatório de paridade"]
  end
  X -->|"HTTPS, sai da tua máquina"| ADF["Data Factory<br/>copia só o que mudou"]
  ADF --> V
  G --> MI
  MV -->|"publicar"| PBI
  SV --> PBI
  SM --> PBI
  SQL --- GW
  GW -->|"números originais"| PBI
```

**Onde entra o gateway?** O *on-premises data gateway* serve o Power BI e o Fabric. **O Databricks não o usa.** Por isso há dois caminhos: o Data Factory leva os dados para o Databricks, e o gateway leva os números originais do SQL Server para o relatório de paridade. As alternativas estão em [Arquitetura e decisões](docs/arquitetura.md).

| Pasta | O que tem |
|---|---|
| `config/contrato.yml` | A lista de tabelas, chaves, dados pessoais e testes de paridade. Tudo lê daqui |
| `origem-sql/` | Avaliar a instância, Change Tracking, CDC, controlo do Data Factory, simular um dia e um incidente |
| `adf/` · `infra/` | A pipeline do Data Factory, e o Bicep que cria tudo no Azure |
| `extrator/` | Alternativa gratuita ao Data Factory, em Python. É também o caminho do CDC |
| `notebooks/` | Bronze, Silver, Gold, procedures, metric view, paridade, governação |
| `pipelines/` | Extra: histórico de clientes com `AUTO CDC` |
| `fabric/` | Semantic view em YAML e medidas DAX |
| `tests/` | 23 testes que correm no GitHub Actions, sem nenhuma ligação |
| `docs/` | [Arquitetura](docs/arquitetura.md) · [CT, CDC e CDF](docs/ct-cdc-cdf.md) · [Camada semântica](docs/camada-semantica.md) · [Segredos e publicação](docs/segredos-e-publicacao.md) · [Custos](docs/custos.md) · [Operação](docs/operacao.md) · [Incidentes](docs/incidentes/README.md) |

## 3. Escolhe o teu percurso

| Percurso | Missões | O que precisas | O que ficas a saber |
|---|---|---|---|
| 🟢 **Quase gratuito** | 0 a 7, com o extrator Python | SQL Server e Databricks. Sem Data Factory nem Fabric | Carga incremental, medalhão, migração de procedures e paridade |
| 🔵 **Empresarial** | 0 a 7 com Data Factory, 10 e 11 | Mais uma subscrição Azure | Ingestão híbrida, segredos, publicação com aprovação e incidentes |
| 🟣 **Completo** | Todas | Mais uma capacidade Fabric F2, ligada poucas horas | Três camadas semânticas e o relatório de paridade |

No percurso quase gratuito, salta na Missão 0 a parte do Azure.

## 4. Acompanha em vídeo

Cada missão tem um vídeo no canal [@ladislauandre98](https://www.youtube.com/@ladislauandre98). São um apoio: consegues fazer o projeto todo só com este README.

| Ep. | Título | Missão | Vídeo |
|---|---|---|---|
| 1 | Quanto vendemos em 1997? O projeto e a arquitetura | [0](#missão-0--preparar) | em breve |
| 2 | Avaliar um SQL Server antes de migrar | [1](#missão-1--conhecer-a-origem) | em breve |
| 3 | SQL Server local para o Azure com Data Factory, sem VPN | [2](#missão-2--a-primeira-extração) | em breve |
| 4 | Bronze e Silver com Auto Loader e MERGE | [3](#missão-3--bronze-e-silver) | em breve |
| 5 | Change Tracking, CDC e CDF: qual é a diferença? | [4](#missão-4--ct-cdc-e-cdf) | em breve |
| 6 | Gold incremental com Change Data Feed | [5](#missão-5--gold) | em breve |
| 7 | Migrar 11 stored procedures e provar que estão certas | [6](#missão-6--procedures-e-paridade) | em breve |
| 8 | Metric views: a métrica definida uma vez | [7](#missão-7--metric-view) | em breve |
| 9 | Do Databricks ao Fabric com uma F2 | [8](#missão-8--fabric-e-as-três-camadas-semânticas) | em breve |
| 10 | Metric view, semantic view ou modelo semântico? | [8](#missão-8--fabric-e-as-três-camadas-semânticas) | em breve |
| 11 | O relatório de paridade, com o gateway | [9](#missão-9--relatório-de-paridade) | em breve |
| 12 | Pronto para uma empresa: jobs, CI/CD, segredos e custos | [10](#missão-10--pronto-para-uma-empresa) | em breve |
| 13 | Um incidente simulado, investigado passo a passo | [11](#missão-11--um-incidente) | em breve |

## 5. As missões

### Missão 0 · Preparar

1. **Cria a `pubsdb`** no SSMS: uma base de dados vazia. Liga-te a ela e corre os scripts oficiais da Microsoft, nesta ordem, em [northwind-pubs](https://github.com/microsoft/sql-server-samples/tree/master/samples/databases/northwind-pubs):
   - `instnwnd (Azure SQL Database).sql`, que não cria base de dados própria;
   - `instpubs.sql`, a partir da primeira linha **depois** de `USE pubs`, e parando antes do `USE master` final.

   Já tens um `.bacpac`? *Databases → Import Data-tier Application*.
2. **Azure:** com a [CLI do Azure](https://learn.microsoft.com/cli/azure/install-azure-cli), na raiz do repositório:

```powershell
az login
az group create -n rg-pubsdb -l westeurope
az deployment group what-if -g rg-pubsdb -f infra/main.bicep -p emailAlertas=<o-teu-email>   # ensaio
az deployment group create  -g rg-pubsdb -f infra/main.bicep -p emailAlertas=<o-teu-email>
```

   Cria o armazenamento, o Data Factory, o Key Vault, as permissões e um alerta por e-mail. Pede-te uma palavra-passe: escolhe-a agora e usa a mesma na Missão 2. Guarda os *outputs* que aparecem no fim.
3. **Databricks:** cria o workspace na mesma região. Depois, no Catalog Explorer:
   - uma *storage credential* com o `accessConnectorId`;
   - duas *external locations*, uma para o contentor `landing` e outra para o `lakehouse`;
   - o catálogo `pubsdb_dev`, com a *managed location* `abfss://lakehouse@<conta>.dfs.core.windows.net/dev`. Com o armazenamento por omissão da Databricks, o Fabric não consegue ler os ficheiros.
4. Clona o repositório na tua máquina e, no Databricks, cria uma **Git folder** com o mesmo endereço.
5. Cria um orçamento com alerta no Azure e confirma que a F2 está **em pausa**.

### Missão 1 · Conhecer a origem

Corre [`00_avaliar_instancia.sql`](origem-sql/00_avaliar_instancia.sql). Não altera nada.

✅ **Feito quando:** sabes dizer a edição do teu SQL Server, que duas tabelas com dados não têm chave primária, e viste os dois valores de 1997.

### Missão 2 · A primeira extração

**No SQL Server**
1. Corre [`01_change_tracking.sql`](origem-sql/01_change_tracking.sql) e [`04_controlo_adf.sql`](origem-sql/04_controlo_adf.sql), com a palavra-passe da Missão 0. A última consulta deve devolver 22 linhas.
2. No *SQL Server Configuration Manager*, ativa o TCP/IP da tua instância e o serviço SQL Server Browser. No SSMS, em *Server Properties → Security*, ativa o modo *SQL Server and Windows Authentication*. Reinicia o serviço.

**Na tua máquina**

3. Instala o [self-hosted integration runtime](https://www.microsoft.com/download/details.aspx?id=39717). No Data Factory Studio, em *Manage → Integration runtimes → shir-local*, copia uma chave e regista-o com ela.
4. Instala o Java de 64 bits (JRE 8, ou JDK 23 com `JAVA_HOME`). O runtime precisa dele para escrever Parquet. Reinicia o runtime.

**No Databricks e no Data Factory**

5. Corre [`00_preparar`](notebooks/00_preparar.sql), com o widget `landing` igual ao output `landingDev`.
6. No Data Factory Studio, abre `pl_pubsdb_landing` e escolhe *Add trigger → Trigger now*, com `ambiente = dev`.

A pipeline é genérica: não tem o nome de nenhuma tabela. Pergunta ao SQL Server o que mudou (`ctl.usp_plano`), copia, corre as procedures originais (`ctl.usp_paridade`) e só no fim confirma o lote. Se falhar a meio, a próxima execução repete, sem perder nada.

✅ **Feito quando:** o contentor `landing/dev` tem 22 pastas de tabelas e a pasta `paridade`.

<details><summary><b>Alternativa gratuita: o extrator em Python</b></summary>

Faz o mesmo sem Data Factory, com a tua conta do Windows. Deixa o widget `landing` vazio no `00_preparar` e, com o [ODBC Driver 18](https://learn.microsoft.com/sql/connect/odbc/download-odbc-driver-for-sql-server) instalado:

```powershell
cd extrator
pip install -r requirements.txt
databricks auth login --host https://<o-teu-workspace>.azuredatabricks.net --profile DEFAULT
python extrair.py --servidor localhost\SQLEXPRESS --sem-enviar   # ensaio: escreve os ficheiros aqui
python extrair.py --servidor localhost\SQLEXPRESS                # envia
```

Não mistures os dois caminhos no mesmo catálogo.

</details>

### Missão 3 · Bronze e Silver

Corre [`01_bronze`](notebooks/01_bronze.py) e [`02_silver`](notebooks/02_silver.py).

- A **Bronze** nunca apaga nada. Se a Silver se estragar, reconstrói-se daqui.
- A **Silver** tem o estado atual, sem os espaços que o `nchar` e o `char` deixam no fim do texto, e com regras de qualidade que param o job.

✅ **Feito quando:** `silver.nw_order_details` tem 2 155 linhas e `silver.nw_orders` tem 830.

### Missão 4 · CT, CDC e CDF

1. Corre [`03_simular_um_dia.sql`](origem-sql/03_simular_um_dia.sql), **uma só vez**.
2. Corre outra vez a pipeline, a Bronze e a Silver.
3. O preço do produto 1 mudou de 18 para 19 e depois para 20. Na Bronze só aparece o 20: o Change Tracking diz *o que* mudou, não *por onde passou*.
4. **Para veres o 19, precisas de CDC**, que não existe na edição Express. Instala a **Standard Developer**, gratuita para desenvolvimento, numa segunda instância. Repete com [`02_cdc.sql`](origem-sql/02_cdc.sql) e o extrator Python, com `--modo cdc` e um catálogo à parte, por exemplo `pubsdb_cdc`.

✅ **Feito quando:** explicas a diferença entre os três por palavras tuas. Resumo em [CT, CDC e CDF](docs/ct-cdc-cdf.md).

### Missão 5 · Gold

Corre [`03_gold`](notebooks/03_gold.py). Na segunda vez, o Change Data Feed diz que encomendas mudaram e só essas são recalculadas.

✅ **Feito quando:** depois da simulação, a mensagem é `fct_vendas: 5 encomendas recalculadas`.

### Missão 6 · Procedures e paridade

1. Corre [`04_procedures`](notebooks/04_procedures.sql) e [`05_metric_view`](notebooks/05_metric_view.py).
2. Corre [`06_paridade`](notebooks/06_paridade.py): 14 casos, 906 valores, comparados um a um.
3. Estraga de propósito: em `silver.valor_linha`, troca `FLOAT` por `DECIMAL(19,4)`, recalcula a Gold com `recalcular_tudo = sim` e vê a paridade falhar por cêntimos. Repõe.

✅ **Feito quando:** aparece *"Paridade total"*.

O que esta migração ensina, e que uma tradução automática deixa passar:

| No SQL Server | Consequência se copiares sem pensar |
|---|---|
| O valor da linha é calculado em `REAL` | Com `DECIMAL`, 23 linhas dão um cêntimo de diferença |
| `AVG` de um `INT` devolve um `INT` | `reptq2` passa a ter casas decimais |
| `SalesByCategory` troca anos desconhecidos por 1998, sem avisar | Quem pede 2026 recebe 1998 |
| `reptq3` tem `AND` e `OR` sem parênteses | Os livros de cozinha entram sempre, com qualquer preço |
| Comparar texto ignora maiúsculas e espaços no fim | `'beverages'` deixa de encontrar `'Beverages'` |

### Missão 7 · Metric view

A receita fica definida uma vez em `gold.metricas_vendas`. Quem pergunta escolhe a data:

```sql
SELECT categoria, MEASURE(receita), MEASURE(ticket_medio)
FROM gold.metricas_vendas WHERE ano_expedicao = 1997 GROUP BY categoria;
```

Cria um dashboard AI/BI e um espaço Genie sobre a metric view. Pergunta: *"Quanto vendemos em 1997?"*. O Genie devia perguntar-te por que data.

✅ **Feito quando:** os dois valores de 1997 saem da mesma métrica.

### Missão 8 · Fabric e as três camadas semânticas

Liga a F2 com hora para desligar: `.\infra\capacidade-fabric.ps1 -Acao ligar -Minutos 90`. Depois segue [Camada semântica](docs/camada-semantica.md): espelhas a Gold e constróis a mesma métrica de três maneiras.

✅ **Feito quando:** os três caminhos dão 617 085,20 e 608 846,87.

### Missão 9 · Relatório de paridade

1. Instala o [on-premises data gateway](https://learn.microsoft.com/data-integration/gateway/service-gateway-install) em modo *standard* e regista-o com a tua conta.
2. No Power BI Desktop, importa do SQL Server as views `Category Sales for 1997` e `Sales by Category`. Junta as mesmas métricas vindas da Gold.
3. Uma página, uma tabela: categoria, valor do SQL Server, valor do Databricks, diferença. A diferença tem de ser 0,00.
4. Publica e, na atualização agendada, escolhe o teu gateway.

✅ **Feito quando:** o relatório atualiza no serviço, com a tua máquina ligada, e a coluna da diferença está toda a zeros.

### Missão 10 · Pronto para uma empresa

Primeiro à mão, em `dev`:

```powershell
$env:BUNDLE_VAR_email_alertas = "<o-teu-email>"
databricks bundle validate
databricks bundle deploy
databricks bundle run pubsdb_diario
```

Depois, como numa equipa. Os passos estão em [Segredos e publicação](docs/segredos-e-publicacao.md):

- **Automático:** o Data Factory corre às 7:00, e o job do Databricks arranca quando o lote chega.
- **Vigiado:** se algo falhar, recebes um e-mail. Se não chegar nada, o [`08_vigia`](notebooks/08_vigia.py) avisa no Teams.
- **Seguro:** palavras-passe no Key Vault e nos *secrets* do Databricks, nunca no Git. [`07_governanca`](notebooks/07_governanca.sql) separa engenharia de analistas.
- **Revisto:** cada mudança entra por *pull request*, passa nos testes e só chega a `prod` com aprovação.
- **Sem contas pessoais:** em `prod`, o dono dos jobs é um *service principal*.

✅ **Feito quando:** mudas uma linha num *pull request*, aprovas, e ela chega a `prod` sem abrires o Databricks.

### Missão 11 · Um incidente

Corre a parte A de [`05_incidente.sql`](origem-sql/05_incidente.sql). Alguém "limpou" uma view no SQL Server e não avisou. Espera pela próxima carga e investiga, com o [guia de incidentes](docs/incidentes/README.md).

✅ **Feito quando:** tens um relatório de uma página, escrito por ti, com o que falhou, como descobriste e o que mudaste.

## 6. Valores de referência

| Verificação | Primeira extração | Depois da simulação |
|---|---|---|
| `silver.nw_customers` | 91 | 92 |
| `silver.nw_orders` | 830 | 830 (+1, −1) |
| `gold.fct_vendas` | 2 155 linhas | 2 132 linhas |
| Receita total | 1 265 793,06 | 1 265 078,34 |
| Receita antes de descontos | 1 354 458,59 | 1 353 643,99 |
| 1997 por data de encomenda | 617 085,20 em 408 encomendas | igual |
| 1997 por data de expedição | 608 846,87 em 398 encomendas | igual |
| Encomendas por expedir | 21 | 18 |
| `gold.fct_vendas_livros` | 21 linhas, 6 676,90 | igual |
| País com mais receita | USA, 245 584,63 | USA, 244 328,91 |

Os valores não têm símbolo de moeda porque a Northwind não diz qual é.

## 7. O que já foi testado

| Parte | Estado |
|---|---|
| Dados e valores de referência | ✅ Calculados a partir dos dados reais da `pubsdb` |
| As 11 funções e os 2 casos de receita | ✅ Corridos em Apache Spark local, contra uma réplica das procedures escrita em Python: 906 valores, 0 diferenças |
| Extrator, MERGE da Silver, comparador e vigia | ✅ Testes automáticos |
| Ficheiros do bundle | ✅ Validados com o esquema oficial da CLI |
| Data Factory | 🟡 A pipeline foi verificada contra o contrato, mas nunca correu |
| `infra/main.bicep` | ⏳ Escrito mas não compilado. Corre sempre o `what-if` primeiro |
| Scripts T-SQL, Auto Loader, CDF, metric view, jobs, publicação para `prod`, Fabric e gateway | ⏳ Por confirmar em ambiente real |

## 8. Regras

- **Nunca publiques o teu `.bacpac`, `.bak` ou `estado_*.json`.** Um `.bacpac` leva logins e detalhes da tua máquina. O `.gitignore` já os exclui.
- Usa só estes dados de exemplo. Nunca dados ou código da tua empresa.
- Se partilhares capturas de ecrã, tapa o ID da subscrição, os endereços e os e-mails.
- Encontraste um erro ou tens uma ideia? Abre uma *issue* ou um *pull request*.

---

<p align="center">Feito por <b>Ladislau André</b> · Licença MIT</p>
