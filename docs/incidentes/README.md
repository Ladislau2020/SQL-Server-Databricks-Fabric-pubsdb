# Investigar um incidente

⚠️ Este guia conta o que vai acontecer. Se queres treinar a sério, corre primeiro a parte A de `05_incidente.sql` e tenta sozinho.

## O que deves ver

1. O Data Factory corre sem erros. A Bronze, a Silver e a Gold também.
2. A tarefa `paridade` falha, e chega um e-mail.
3. Falham **dois casos em catorze**: `employee_sales_by_country_1997` e `sales_by_year_1997`, com 44 diferenças em 398 encomendas cada um.
4. A maior diferença é de 0,0125. O total de 1997 quase não mexe: 608 846,8700 passa a 608 846,8756.

## Perguntas que levam à causa

| Pergunta | O que descobres |
|---|---|
| Falha tudo ou só uma parte? | Só dois casos. Não é a carga |
| O que têm em comum os que falham? | Ambos usam a view `Order Subtotals`. Os outros não |
| O que mudou, de que lado? | No Git, nada. No SQL Server, `modify_date` da view é de hoje |
| Que tipo de diferença é? | Milésimos: é arredondamento, não são linhas em falta |

## Decidir

O erro está na origem, não no Databricks. A tentação é aumentar a tolerância do teste para 0,02 e seguir. **Não o faças:** esconde este erro e todos os seguintes. Fala com quem mudou a view, repõe-na (parte B) e corre a carga outra vez.

E se a mudança fosse intencional? Então é uma decisão de negócio: atualiza a função, com data e com o nome de quem decidiu.

## Escrever

Copia [`modelo.md`](modelo.md) para `AAAA-MM-DD-titulo.md` e preenche-o com o **teu** incidente, com horas verdadeiras. Uma página chega.

Outro incidente para treinar: desliga a máquina antes da carga das 7:00 e vê quanto tempo demoras a saber.
