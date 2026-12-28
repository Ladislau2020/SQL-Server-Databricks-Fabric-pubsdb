# Operação: quando alguma coisa falha

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Extrator: `Login failed` | A tua conta do Windows não tem acesso | Dá-lhe `db_datareader` e `VIEW CHANGE TRACKING`, e `EXECUTE` em `dbo` |
| Extrator: *Snapshot isolation ... not allowed* | Falta `ALLOW_SNAPSHOT_ISOLATION` | Corre `01_change_tracking.sql` |
| Extrator: *histórico já foi limpo* | Esteve parado mais tempo do que a retenção | Nada: faz uma cópia completa sozinho |
| `02_silver` para em *Qualidade* | Dados inválidos na origem | Corrige na origem e extrai outra vez. Não alteres a Silver à mão |
| `06_paridade` falha num caso | A lógica mudou de um dos lados | Vê as diferenças no notebook. Compara a data de alteração da procedure |
| `06_paridade` falha em todos | A Silver não recebeu o último lote | Corre o job completo e não só esta tarefa |
| O job não arranca | O gatilho está em pausa | Em `dev` é normal. Usa `databricks bundle run` |
| Fabric: tabelas vazias ou com erro | F2 em pausa, ou storage sem acesso | Liga a F2 e confirma as permissões no ADLS |

## Procedimentos

**Refazer a Silver e a Gold.** Apaga a tabela da Silver e as linhas dela em `controlo.marcas_silver`, corre `02_silver`, e depois `03_gold` com `recalcular_tudo = sim`. A origem não é tocada.

**Copiar tudo outra vez.** `python extrair.py --completo`. A Silver compara e só altera o que for diferente.

**Tabela nova.** Junta uma linha a `contrato.yml`. Se usas CDC, junta-a também a `02_cdc.sql`: um teste avisa se te esqueceres.

**Mudar uma regra de negócio.** Primeiro o caso de paridade e só depois a função. Regista a data e quem decidiu.

## Antes de ir para produção numa empresa

- [ ] Service principal para o job (`run_as`) e outro para o extrator, sem contas pessoais
- [ ] Extrator num servidor e não num portátil, com dono e substituto
- [ ] Catálogos `dev` e `prod` separados, com `databricks bundle deploy -t prod` só a partir do `main`
- [ ] Alertas de falha por e-mail no job
- [ ] Prazo de conservação dos dados pessoais na Bronze. Um pedido de apagamento tem de chegar também lá
- [ ] Plano de corte: semanas em paralelo, critério de paridade assinado, e como voltar atrás
- [ ] Dono de cada métrica, com nome
