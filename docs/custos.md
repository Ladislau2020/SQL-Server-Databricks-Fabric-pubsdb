# Custos: como fazer isto com pouco orçamento

**A F2 é o maior risco.** A 0,36 USD por hora (US West 2, varia com a região), ligada o mês inteiro custa cerca de 263 USD. Com um crédito de 150 USD por mês, por exemplo, acaba em 17 dias, mesmo sem ninguém a usar.

| Uso da F2 | Custo aproximado por mês |
|---|---|
| Sempre ligada | 263 USD |
| 2 horas por dia | 22 USD |
| 10 horas no total, só para as missões 8 e 9 | 4 USD |

## Regras que cortam quase tudo

1. **F2 sempre em pausa.** Liga-a com hora para desligar: `.\infra\capacidade-fabric.ps1 -Acao ligar -Minutos 90`. No fim, confirma com `-Acao estado`.
2. **Só precisas dela para os caminhos 2 e 3.** A metric view publicada em Import e o relatório de paridade vivem num workspace Pro, sem capacidade.
3. **Serverless com paragem automática.** SQL warehouse *2X-Small* e *auto stop* no mínimo. Nunca deixes um dashboard aberto com atualização automática.
4. **O job só corre com ficheiros novos** e usa o modo *Standard*, mais barato. Tem um limite de uma hora.
5. **O Data Factory paga-se por execução**, a 1,50 USD por mil atividades e 0,10 USD por hora de cópia no runtime local. Aqui só se copiam as tabelas que mudaram, por isso uma carga diária fica por cêntimos. Para o agendamento quando não estiveres a usar o projeto.
6. **Ensaia na [Databricks Free Edition](https://docs.databricks.com/aws/en/getting-started/free-edition).** Deve chegar para as missões 2 a 7, com o extrator Python: cria os esquemas no catálogo `workspace` e usa `--volume /Volumes/workspace/bronze/landing`. Deixa o Azure para o Data Factory e o Fabric.
7. **Nada de Lakeflow Connect com gateway neste orçamento.** É uma VM sempre ligada.
8. **Não uses Spark no Fabric.** As transformações já estão feitas no Databricks.

O crédito cobre toda a subscrição, não só o Fabric. Cria alertas de orçamento aos 25%, 50% e 80%. Um alerta avisa, mas não para nada.

## Ver o que gastaste

A última célula de `07_governanca` mostra os DBU por dia. No Fabric, instala a app *Capacity Metrics*. Atenção: ao pausar, o consumo que estava a ser distribuído pelas horas seguintes é cobrado de uma vez.

Os preços mudam. Confirma na [calculadora do Azure](https://azure.microsoft.com/pricing/calculator/).

## Limpeza no fim

1. `databricks bundle destroy`
2. `Unregister-ScheduledTask -TaskName pubsdb-extrator`
3. Desinstala o integration runtime da tua máquina.
4. No Azure, apaga o grupo `rg-pubsdb`, a capacidade Fabric e o workspace Databricks. Confirma antes que não têm outros projetos. O Key Vault apagado fica 7 dias recuperável, e o nome só se liberta depois.
