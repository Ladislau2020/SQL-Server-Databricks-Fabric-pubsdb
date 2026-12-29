/* 05 · Um incidente simulado
   Alguém "limpa" a view Order Subtotals: parece que dividir e multiplicar por 100 não serve para nada.
   Serve: é esse passo que arredonda cada linha ao cêntimo. Ninguém avisa a equipa de dados.
   Corre a PARTE A, espera pela próxima carga e descobre o que aconteceu. Guia: docs/incidentes/README.md */

-- PARTE A · Provocar
CREATE OR ALTER VIEW dbo.[Order Subtotals] AS
SELECT OrderID, SUM(CONVERT(MONEY, UnitPrice * Quantity * (1 - Discount))) AS Subtotal
FROM dbo.[Order Details] GROUP BY OrderID;
GO

/* PARTE B · Repor (seleciona e corre só quando acabares a investigação)

CREATE OR ALTER VIEW dbo.[Order Subtotals] AS
SELECT "Order Details".OrderID, SUM(CONVERT(MONEY, ("Order Details".UnitPrice * Quantity * (1 - Discount) / 100)) * 100) AS Subtotal
FROM "Order Details" GROUP BY "Order Details".OrderID;
*/

/* Pista para a investigação: quem mudou, e quando?
SELECT name, modify_date FROM sys.objects WHERE type IN ('V', 'P') ORDER BY modify_date DESC;
*/
