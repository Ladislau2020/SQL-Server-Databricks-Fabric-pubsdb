# Segredos e publicação

## Onde vive cada segredo

| Segredo | Onde fica | Quem o lê |
|---|---|---|
| Palavra-passe do SQL Server (`adf_leitor`) | Azure Key Vault, `sql-adf-leitor` | Só a identidade do Data Factory |
| Endereço do canal do Teams | *Secret scope* do Databricks, `pubsdb/teams_webhook` | Só o vigia |
| E-mail dos alertas | Segredo do GitHub, `EMAIL_ALERTAS` | Só a publicação |
| Data Factory → armazenamento e Key Vault | Não existe: usa identidade gerida | — |
| Databricks → armazenamento | Não existe: usa o *access connector* | — |
| GitHub → Databricks | Não existe: usa um token temporário (OIDC) | — |

**O melhor segredo é o que não existe.** Metade destas ligações não tem palavra-passe nenhuma.

**Porquê o Key Vault, se o Databricks já tem secrets?** Porque o Data Factory não consegue ler os secrets do Databricks. O contrário é possível: um *secret scope* pode apontar para um Key Vault. Mas esse *scope* dá acesso a **todos** os segredos do cofre, e os notebooks não precisam da palavra-passe do SQL Server. Por isso ficam separados.

## Criar o segredo do Databricks

```powershell
databricks secrets create-scope pubsdb
databricks secrets put-secret pubsdb teams_webhook      # pede o valor, não o escrevas na linha de comandos
databricks secrets put-acl pubsdb <application-id-do-service-principal> READ
```

O endereço vem do Teams: no canal, *Workflows → Send webhook alerts to a channel*. O Databricks esconde os segredos nos resultados dos notebooks, mas quem tiver READ consegue lê-los. A proteção é a permissão, não o esconder.

## Preparar a produção

1. **Dados:** cria o catálogo `pubsdb_prod` com a localização `lakehouse/prod`. Corre `00_preparar` com `catalogo = pubsdb_prod` e `landing` igual ao output `landingProd`.
2. **Service principal:** cria-o na consola da conta do Databricks. Dá-lhe acesso ao workspace, `ALL PRIVILEGES` no catálogo `pubsdb_prod` e READ no *secret scope*.
3. **Confiança no GitHub:** diz ao Databricks que aceite este repositório, e só no ambiente `prod`:

```powershell
databricks account service-principal-federation-policy create <id-numerico-do-sp> --json '{"oidc_policy": {"issuer": "https://token.actions.githubusercontent.com", "audiences": ["<id-da-conta-databricks>"], "subject": "repo:<dono>/<repositorio>:environment:prod"}}'
```

   ⚠️ Nos repositórios criados desde 15 de julho de 2026, o formato do `subject` é diferente. Confirma-o na [documentação](https://learn.microsoft.com/azure/databricks/dev-tools/auth/provider-github). Se mudares o nome do repositório, muda também a política.

4. **GitHub:**
   - *Settings → Environments → New → `prod`*, com **Required reviewers**;
   - nesse ambiente, o segredo `EMAIL_ALERTAS`;
   - em *Secrets and variables → Actions → Variables*, `DATABRICKS_HOST` e `DATABRICKS_CLIENT_ID`;
   - em *Rules → Rulesets*, proteger o `main`: só por *pull request* e com os testes a passar.
5. **Data Factory:** para alimentar a produção todos os dias, publica o Bicep com `-p ambienteDiario=prod` e inicia o `tr_diario`.

6. **Primeira carga:** corre a pipeline com `ambiente = prod`. O job corre, e a tarefa `paridade` falha: é de esperar, porque ainda não há funções nem metric view. Corre `04_procedures`, `05_metric_view` e `07_governanca` em `pubsdb_prod`, com o service principal ou dando-lhe depois a propriedade dos objetos, e repete a tarefa. Daqui para a frente fica verde.

Enquanto `DATABRICKS_HOST` não existir, a publicação é saltada e só correm os testes.

## O caminho de uma mudança

`ramo` → *pull request* → testes → revisão → `main` → testes → **aprovação** → `prod`

Para voltar atrás: *Revert* no pull request. Passa pelo mesmo caminho.

As funções das procedures e a metric view não fazem parte do job. Quando as mudares, corre os notebooks 04 e 05 em `prod` depois da publicação.
