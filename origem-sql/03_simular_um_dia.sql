/* 03 · Um dia de trabalho na empresa. Corre UMA vez, depois da primeira extração.
   Só mexe em 1998: os números de 1997 não mudam e servem sempre de referência. */
SET XACT_ABORT ON;
BEGIN TRANSACTION;

-- Um cliente novo, que faz logo uma encomenda
INSERT INTO dbo.Customers (CustomerID, CompanyName, ContactName, City, Country)
VALUES (N'LUSOF', N'Mercearia Lusófona', N'Contacto Fictício', N'Lisboa', N'Portugal');

DECLARE @id INT;
INSERT INTO dbo.Orders (CustomerID, EmployeeID, OrderDate, RequiredDate, ShipVia, Freight, ShipCity, ShipCountry)
VALUES (N'LUSOF', 1, '19980507', '19980604', 1, 25.00, N'Lisboa', N'Portugal');
SET @id = SCOPE_IDENTITY();
INSERT INTO dbo.[Order Details] (OrderID, ProductID, UnitPrice, Quantity, Discount)
VALUES (@id, 1, 18.00, 10, 0), (@id, 2, 19.00, 20, 0.05);

-- Um cliente muda de cidade
UPDATE dbo.Customers SET City = N'Hamburg' WHERE CustomerID = N'ALFKI';

-- Três encomendas pendentes são expedidas
UPDATE dbo.Orders SET ShippedDate = '19980507' WHERE OrderID IN (11008, 11019, 11039);

-- Uma encomenda é apagada, com as suas linhas
DELETE FROM dbo.[Order Details] WHERE OrderID = 11077;
DELETE FROM dbo.Orders WHERE OrderID = 11077;
COMMIT;
GO
-- O mesmo preço muda duas vezes, em duas transações.
-- O Change Tracking só vai mostrar 20,00. O CDC mostra 19,00 e 20,00.
UPDATE dbo.Products SET UnitPrice = 19.00 WHERE ProductID = 1;
GO
UPDATE dbo.Products SET UnitPrice = 20.00 WHERE ProductID = 1;
GO
