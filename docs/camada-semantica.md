# Três camadas semânticas, a mesma métrica

| | Metric view | Semantic view | Modelo semântico |
|---|---|---|---|
| **Onde** | Databricks, Unity Catalog | Fabric, dentro de um lakehouse | Fabric ou Power BI |
| **Escreve-se em** | YAML e SQL | YAML e DAX | DAX |
| **Quem a usa** | SQL, dashboards AI/BI, Genie, e o Power BI depois de publicada | Power BI e agentes, através do modelo que gera | Power BI, Excel, agentes |
| **Estado (dez. 2026)** | Disponível. Publicar para o Power BI está em beta | Preview | Disponível |
| **Escolhe quando** | As métricas também são usadas fora do Power BI | Queres a definição em texto, junto dos dados do Fabric | Precisas de tudo o que o Power BI faz |

A minha regra para este projeto: **a metric view é a fonte oficial**, porque é testada contra as procedures em cada execução. As outras duas têm de dar o mesmo.

## Levar a Gold para o Fabric

1. Em Fabric: **New item → Mirrored Azure Databricks catalog**. Escolhe `pubsdb_dev` e só as tabelas do esquema `gold`: as dimensões e `fct_vendas`. Os dados não são copiados.
2. **Não aparecem:** views, funções e metric views. É normal, só as tabelas passam.
3. **As permissões do Unity Catalog não passam.** Quem tiver acesso no Fabric vê tudo o que espelhaste. É por isso que a Gold não tem dados pessoais.
4. Se o Spark do Fabric não conseguir ler uma tabela, a causa provável são os *catalog commits*. No Databricks: `ALTER TABLE gold.fct_vendas DROP FEATURE 'catalogManaged'`.

## Caminho 1 · Metric view publicada no Power BI

1. Um administrador ativa **Publish Metric Views To Power BI** na página *Previews* do Databricks.
2. No Catalog Explorer, abre `gold.metricas_vendas` e publica para um workspace do Power BI, em modo **Import**. Depois atualiza o modelo.
3. As medidas são convertidas em DAX. Só passam as que usam colunas declaradas em `fields`: por isso `valor_liquido` e `order_id` lá estão.

💡 Em Import e num workspace Pro, este caminho não gasta a F2.

## Caminho 2 · Semantic view do Fabric

1. Cria um workspace **sem ligação ao Git**: em preview, a publicação não funciona com Git nem com *deployment pipelines*.
2. Cria um lakehouse com esquemas e, em `dbo`, atalhos para `fct_vendas`, `dim_produto`, `dim_cliente`, `dim_vendedor` e `dim_data`.
3. **New semantic view**, nome `vendas`. Substitui o ficheiro inicial por [`schema.yaml`](../fabric/semantic-view/vendas/schema.yaml) e carrega [`metrics.yaml`](../fabric/semantic-view/vendas/metrics.yaml).
4. Botão direito na pasta → **Publish**. O Fabric cria um modelo Direct Lake só de leitura.

⚠️ A documentação não diz se as tabelas podem ser atalhos. Se a publicação falhar por isso, copia as cinco tabelas para o lakehouse: são menos de 8 000 linhas.

Todas as relações são ativas, e só pode haver um caminho entre duas tabelas. Por isso `Receita Expedida` usa `TREATAS` em vez de uma segunda relação.

## Caminho 3 · Modelo semântico feito à mão

1. Cria um modelo semântico sobre o catálogo espelhado, com as relações descritas em [`medidas_modelo_semantico.dax`](../fabric/medidas_modelo_semantico.dax).
2. Na vista de consulta DAX, cola o ficheiro e escolhe **Update model with changes**.
3. Aqui há uma relação inativa para a data de expedição, usada com `USERELATIONSHIP`.

## O teste final

Corre em cada modelo. Muda os nomes das tabelas conforme o caminho.

```dax
EVALUATE
SUMMARIZECOLUMNS ( 'datas'[ano], "Receita", [Receita], "Expedida", [Receita Expedida], "Encomendas", [Encomendas] )
```

| Ano | Receita | Receita expedida | Encomendas |
|---|---|---|---|
| 1996 | 208 083,98 | 193 316,57 | 152 |
| 1997 | 617 085,20 | 608 846,87 | 408 |
| 1998, antes da simulação | 440 623,88 | 437 692,19 | 270 |
| 1998, depois da simulação | 439 909,16 | 445 539,09 | 270 |

No caminho 1, compara `receita` por `ano_encomenda` e depois por `ano_expedicao`.
