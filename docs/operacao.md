# Operação: quando alguma coisa falha

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Data Factory: runtime *offline* | A tua máquina está desligada ou suspensa | Liga-a. O runtime volta sozinho. Depois corre a pipeline à mão |
| Data Factory: erro de JRE ou `JAVA_HOME` | Falta o Java de 64 bits | Instala-o e reinicia o runtime |
| Data Factory: `Cannot connect to SQL Server` | TCP/IP desligado, ou só autenticação do Windows | Missão 2, passo 2 |
| Data Factory: sem acesso ao Key Vault | As permissões demoram uns minutos a propagar | Espera 10 minutos e tenta outra vez |
| Vigia: *Sem dados novos* | Nada chegou nas últimas 26 horas | Vê primeiro o runtime, depois o agendamento, depois o job |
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

**Copiar tudo outra vez.** Corre a pipeline com `completo = true` ou, no extrator, `python extrair.py --completo`. A Silver compara e só altera o que for diferente.

**Tabela nova.** Junta uma linha a `contrato.yml` e a `04_controlo_adf.sql`, e também a `02_cdc.sql` se tiver chave primária. Um teste avisa se te esqueceres.

**Mudar uma regra de negócio.** Primeiro o caso de paridade e só depois a função. Regista a data e quem decidiu.

## Antes de ir para produção numa empresa

- [ ] Integration runtime em dois servidores e não num portátil, com dono e substituto
- [ ] Workspaces separados para `dev` e `prod`, e não só catálogos
- [ ] Rede privada para o armazenamento e o Key Vault
- [ ] Rotação da palavra-passe do `adf_leitor`, com data marcada
- [ ] Prazo de conservação dos dados pessoais na Bronze. Um pedido de apagamento tem de chegar também lá
- [ ] Plano de corte: semanas em paralelo, critério de paridade assinado, e como voltar atrás
- [ ] Dono de cada métrica, com nome
