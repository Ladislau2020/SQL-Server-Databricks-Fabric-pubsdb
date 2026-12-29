/* 04 · Preparar o SQL Server para o Azure Data Factory
   O Data Factory não sabe nada das tabelas: pergunta ao SQL Server "o que há para copiar?" e copia.
   Corre primeiro 01_change_tracking.sql. Este script pode correr as vezes que quiseres. */

-- 1. Esquema de controlo, separado das tabelas do negócio
IF SCHEMA_ID('ctl') IS NULL EXEC ('CREATE SCHEMA ctl');
GO
IF OBJECT_ID('ctl.tabelas') IS NULL
    CREATE TABLE ctl.tabelas (origem SYSNAME NOT NULL PRIMARY KEY, destino SYSNAME NOT NULL UNIQUE);
IF OBJECT_ID('ctl.marcas') IS NULL
    CREATE TABLE ctl.marcas (ambiente VARCHAR(10) NOT NULL, destino SYSNAME NOT NULL, versao BIGINT NOT NULL, lote CHAR(16) NOT NULL,
                             CONSTRAINT PK_marcas PRIMARY KEY (ambiente, destino));
IF OBJECT_ID('ctl.lotes') IS NULL
    CREATE TABLE ctl.lotes (ambiente VARCHAR(10) NOT NULL, lote CHAR(16) NOT NULL, destino SYSNAME NOT NULL, tipo CHAR(1) NOT NULL,
                            linhas BIGINT NOT NULL, ate BIGINT NOT NULL, criado_em DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
                            confirmado_em DATETIME2(0) NULL, CONSTRAINT PK_lotes PRIMARY KEY (ambiente, lote, destino));
GO
-- A mesma lista de config/contrato.yml (um teste automático confirma que são iguais)
DELETE FROM ctl.tabelas;
INSERT INTO ctl.tabelas (origem, destino) VALUES
 (N'Categories', N'nw_categories'), (N'Customers', N'nw_customers'), (N'Employees', N'nw_employees'),
 (N'EmployeeTerritories', N'nw_employee_territories'), (N'Orders', N'nw_orders'), (N'Order Details', N'nw_order_details'),
 (N'Products', N'nw_products'), (N'Region', N'nw_region'), (N'Shippers', N'nw_shippers'), (N'Suppliers', N'nw_suppliers'),
 (N'Territories', N'nw_territories'), (N'authors', N'pubs_authors'), (N'publishers', N'pubs_publishers'),
 (N'pub_info', N'pubs_pub_info'), (N'titles', N'pubs_titles'), (N'titleauthor', N'pubs_titleauthor'), (N'stores', N'pubs_stores'),
 (N'sales', N'pubs_sales'), (N'jobs', N'pubs_jobs'), (N'employee', N'pubs_employee'), (N'roysched', N'pubs_roysched'),
 (N'discounts', N'pubs_discounts');
GO

-- 2. O plano: uma linha por tabela que tem alguma coisa para copiar, já com a consulta pronta
CREATE OR ALTER PROCEDURE ctl.usp_plano @ambiente VARCHAR(10), @completo BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @agora DATETIME2(0) = SYSUTCDATETIME(), @ate BIGINT = CHANGE_TRACKING_CURRENT_VERSION();
    IF @ate IS NULL THROW 50001, 'O Change Tracking não está ativo. Corre 01_change_tracking.sql.', 1;

    DECLARE @lote CHAR(16) = CONVERT(CHAR(8), @agora, 112) + 'T' + REPLACE(CONVERT(CHAR(8), @agora, 108), ':', '') + 'Z';
    DECLARE @plano TABLE (destino SYSNAME, tipo CHAR(1), consulta NVARCHAR(MAX));
    DECLARE @origem SYSNAME, @destino SYSNAME, @objeto INT, @tabela NVARCHAR(300), @cols NVARCHAR(MAX), @juncao NVARCHAR(MAX),
            @chave1 SYSNAME, @desde BIGINT, @tipo CHAR(1), @meta NVARCHAR(400), @consulta NVARCHAR(MAX), @conta NVARCHAR(MAX), @n BIGINT;

    DECLARE c CURSOR LOCAL STATIC READ_ONLY FORWARD_ONLY FOR SELECT origem, destino FROM ctl.tabelas ORDER BY destino;
    OPEN c; FETCH NEXT FROM c INTO @origem, @destino;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SELECT @tabela = N'dbo.' + QUOTENAME(@origem), @objeto = OBJECT_ID(N'dbo.' + QUOTENAME(@origem)), @chave1 = NULL, @juncao = NULL, @desde = NULL;

        -- Chave primária, lida do próprio SQL Server
        DECLARE @chaves TABLE (nome SYSNAME, ordem INT);
        DELETE FROM @chaves;
        INSERT INTO @chaves
        SELECT col.name, ic.key_ordinal FROM sys.indexes i
        JOIN sys.index_columns ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id
        JOIN sys.columns col ON col.object_id = ic.object_id AND col.column_id = ic.column_id
        WHERE i.object_id = @objeto AND i.is_primary_key = 1;
        SELECT @chave1 = nome FROM @chaves WHERE ordem = 1;
        SELECT @juncao = STRING_AGG(CAST(N't.' + QUOTENAME(nome) + N' = ct.' + QUOTENAME(nome) AS NVARCHAR(MAX)), N' AND ') FROM @chaves;

        IF @completo = 0 AND @chave1 IS NOT NULL
            SELECT @desde = versao FROM ctl.marcas WHERE ambiente = @ambiente AND destino = @destino;
        -- Ficámos para trás da retenção? Então só uma cópia completa é segura.
        IF @desde < ISNULL(CHANGE_TRACKING_MIN_VALID_VERSION(@objeto), 9223372036854775807) SET @desde = NULL;
        SET @tipo = CASE WHEN @desde IS NULL THEN 'S' ELSE 'C' END;

        -- Colunas, sem imagens e com tipos que o Parquet entende
        SELECT @cols = STRING_AGG(CAST(
                 CASE WHEN ic.DATA_TYPE = 'ntext'   THEN N'CAST(' + r.ref + N' AS NVARCHAR(MAX))'
                      WHEN ic.DATA_TYPE = 'text'    THEN N'CAST(' + r.ref + N' AS VARCHAR(MAX))'
                      WHEN ic.DATA_TYPE = 'money'   THEN N'CAST(' + r.ref + N' AS DECIMAL(19,4))'
                      WHEN ic.DATA_TYPE = 'tinyint' THEN N'CAST(' + r.ref + N' AS SMALLINT)'
                      ELSE r.ref END + N' AS ' + QUOTENAME(ic.COLUMN_NAME) AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY ic.ORDINAL_POSITION)
        FROM INFORMATION_SCHEMA.COLUMNS ic
        CROSS APPLY (SELECT CASE WHEN @tipo = 'C' AND EXISTS (SELECT 1 FROM @chaves k WHERE k.nome = ic.COLUMN_NAME) THEN N'ct.' ELSE N't.' END
                            + QUOTENAME(ic.COLUMN_NAME) AS ref) r
        WHERE ic.TABLE_SCHEMA = 'dbo' AND ic.TABLE_NAME = @origem AND ic.DATA_TYPE <> 'image';
        IF @cols IS NULL THROW 50002, 'Há uma tabela em ctl.tabelas que não existe em dbo, ou sem permissão de leitura.', 1;

        SET @meta = N', ''' + @lote + N''' AS _lote, ''ct'' AS _modo, CAST(SYSUTCDATETIME() AS DATETIME) AS _extraido_em';
        IF @tipo = 'S'
            SELECT @consulta = N'SELECT ''S'' AS _op, ''' + RIGHT(REPLICATE('0', 20) + CAST(@ate AS VARCHAR(20)), 20) + N''' AS _seq, '
                             + @cols + @meta + N' FROM ' + @tabela + N' AS t',
                   @conta = N'SELECT @n = COUNT_BIG(*) FROM ' + @tabela;
        ELSE
            SELECT @consulta = N'SELECT CASE WHEN t.' + QUOTENAME(@chave1) + N' IS NULL THEN ''D'' ELSE ct.SYS_CHANGE_OPERATION END AS _op, '
                             + N'RIGHT(REPLICATE(''0'', 20) + CAST(ct.SYS_CHANGE_VERSION AS VARCHAR(20)), 20) AS _seq, ' + @cols + @meta
                             + N' FROM CHANGETABLE(CHANGES ' + @tabela + N', ' + CAST(@desde AS NVARCHAR(20)) + N') AS ct LEFT JOIN ' + @tabela
                             + N' AS t ON ' + @juncao + N' WHERE ct.SYS_CHANGE_VERSION <= ' + CAST(@ate AS NVARCHAR(20)),
                   @conta = N'SELECT @n = COUNT_BIG(*) FROM CHANGETABLE(CHANGES ' + @tabela + N', ' + CAST(@desde AS NVARCHAR(20))
                          + N') AS ct WHERE ct.SYS_CHANGE_VERSION <= ' + CAST(@ate AS NVARCHAR(20));

        EXEC sys.sp_executesql @conta, N'@n BIGINT OUTPUT', @n = @n OUTPUT;
        INSERT INTO ctl.lotes (ambiente, lote, destino, tipo, linhas, ate) VALUES (@ambiente, @lote, @destino, @tipo, @n, @ate);
        IF @n > 0 INSERT INTO @plano VALUES (@destino, @tipo, @consulta);   -- sem alterações, não gastamos uma cópia

        FETCH NEXT FROM c INTO @origem, @destino;
    END;
    CLOSE c; DEALLOCATE c;

    -- Nunca vem vazio: roysched e discounts não têm chave primária e vão sempre completas
    SELECT @lote AS lote, destino, @lote + '_' + tipo + '.parquet' AS ficheiro, consulta FROM @plano ORDER BY destino;
END;
GO

-- 3. Só depois de tudo copiado é que avançamos a marca
CREATE OR ALTER PROCEDURE ctl.usp_confirmar @ambiente VARCHAR(10), @lote CHAR(16)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRANSACTION;
        UPDATE m SET versao = l.ate, lote = l.lote FROM ctl.marcas m
        JOIN ctl.lotes l ON l.ambiente = m.ambiente AND l.destino = m.destino WHERE l.ambiente = @ambiente AND l.lote = @lote;
        INSERT INTO ctl.marcas (ambiente, destino, versao, lote)
        SELECT l.ambiente, l.destino, l.ate, l.lote FROM ctl.lotes l
        WHERE l.ambiente = @ambiente AND l.lote = @lote
          AND NOT EXISTS (SELECT 1 FROM ctl.marcas m WHERE m.ambiente = l.ambiente AND m.destino = l.destino);
        UPDATE ctl.lotes SET confirmado_em = SYSUTCDATETIME() WHERE ambiente = @ambiente AND lote = @lote;
    COMMIT;
END;
GO

-- 4. A verdade para a paridade: corre as procedures originais e devolve (caso, chave, metrica, valor)
--    Tem de dar o mesmo que comum/paridade.py: m1, m2... são as posições das colunas em config/contrato.yml
CREATE OR ALTER PROCEDURE ctl.usp_paridade @lote CHAR(16)
AS
BEGIN
    SET NOCOUNT ON;
    CREATE TABLE #r (caso VARCHAR(60) COLLATE DATABASE_DEFAULT, chave NVARCHAR(400) COLLATE DATABASE_DEFAULT, metrica VARCHAR(10) COLLATE DATABASE_DEFAULT, valor DECIMAL(38,4));

    CREATE TABLE #autor (a NVARCHAR(100));
    INSERT INTO #autor EXEC dbo.byroyalty @percentage = 100;
    INSERT INTO #r SELECT 'byroyalty_100', RTRIM(a), 'linhas', COUNT(*) FROM #autor GROUP BY RTRIM(a);

    CREATE TABLE #hist (a NVARCHAR(100), b INT);
    INSERT INTO #hist EXEC dbo.CustOrderHist @CustomerID = N'ALFKI';
    INSERT INTO #r SELECT 'cust_order_hist_ALFKI', RTRIM(a), 'm1', b FROM #hist;

    CREATE TABLE #det (a NVARCHAR(100), b MONEY, c SMALLINT, d INT, e MONEY);
    INSERT INTO #det EXEC dbo.CustOrdersDetail @OrderID = 10248;
    INSERT INTO #r SELECT 'cust_orders_detail_10248', RTRIM(a), v.m, v.x
    FROM #det CROSS APPLY (VALUES ('m1', CAST(b AS DECIMAL(38,4))), ('m2', CAST(c AS DECIMAL(38,4))), ('m3', CAST(d AS DECIMAL(38,4))), ('m4', CAST(e AS DECIMAL(38,4)))) v(m, x);

    CREATE TABLE #enc (a INT, b DATETIME, c DATETIME, d DATETIME);
    INSERT INTO #enc EXEC dbo.CustOrdersOrders @CustomerID = N'ALFKI';
    INSERT INTO #r SELECT 'cust_orders_orders_ALFKI', k, 'linhas', COUNT(*) FROM (
        SELECT CAST(a AS NVARCHAR(20)) + '|' + ISNULL(CONVERT(CHAR(10), b, 23), 'NULL') + '|' + ISNULL(CONVERT(CHAR(10), c, 23), 'NULL')
               + '|' + ISNULL(CONVERT(CHAR(10), d, 23), 'NULL') AS k FROM #enc) x GROUP BY k;

    CREATE TABLE #pais (a NVARCHAR(50), b NVARCHAR(50), c NVARCHAR(50), d DATETIME, e INT, f MONEY);
    INSERT INTO #pais EXEC dbo.[Employee Sales by Country] @Beginning_Date = '19970101', @Ending_Date = '19971231';
    INSERT INTO #r SELECT 'employee_sales_by_country_1997', ISNULL(RTRIM(a), 'NULL') + '|' + RTRIM(b) + '|' + RTRIM(c) + '|' + CONVERT(CHAR(10), d, 23) + '|' + CAST(e AS NVARCHAR(20)), 'm5', f FROM #pais;

    CREATE TABLE #ano (a DATETIME, b INT, c MONEY, d NVARCHAR(30));
    INSERT INTO #ano EXEC dbo.[Sales by Year] @Beginning_Date = '19970101', @Ending_Date = '19971231';
    INSERT INTO #r SELECT 'sales_by_year_1997', CONVERT(CHAR(10), a, 23) + '|' + CAST(b AS NVARCHAR(20)) + '|' + RTRIM(d), 'm2', c FROM #ano;

    CREATE TABLE #cat (a NVARCHAR(100), b DECIMAL(38,2));
    INSERT INTO #cat EXEC dbo.SalesByCategory @CategoryName = N'Beverages', @OrdYear = N'1997';
    INSERT INTO #r SELECT 'sales_by_category_beverages_1997', RTRIM(a), 'm1', b FROM #cat;
    DELETE FROM #cat;
    INSERT INTO #cat EXEC dbo.SalesByCategory @CategoryName = N'beverages', @OrdYear = N'2026';
    INSERT INTO #r SELECT 'sales_by_category_ano_invalido', RTRIM(a), 'm1', b FROM #cat;

    CREATE TABLE #dez (a NVARCHAR(100), b MONEY);
    INSERT INTO #dez EXEC dbo.[Ten Most Expensive Products];
    INSERT INTO #r SELECT 'ten_most_expensive_products', RTRIM(a), 'm1', b FROM #dez;

    CREATE TABLE #q1 (a NVARCHAR(50), b MONEY);
    INSERT INTO #q1 EXEC dbo.reptq1;
    INSERT INTO #r SELECT 'reptq1', RTRIM(a), 'm1', b FROM #q1;

    CREATE TABLE #q2 (a NVARCHAR(50), b NVARCHAR(50), c INT);
    INSERT INTO #q2 EXEC dbo.reptq2;
    INSERT INTO #r SELECT 'reptq2', RTRIM(a) + '|' + RTRIM(b), 'm2', c FROM #q2;

    CREATE TABLE #q3 (a NVARCHAR(50), b NVARCHAR(50), c INT);
    INSERT INTO #q3 EXEC dbo.reptq3 @lolimit = 5, @hilimit = 20, @type = 'business';
    INSERT INTO #r SELECT 'reptq3_business', RTRIM(a) + '|' + RTRIM(b), 'm2', c FROM #q3;

    INSERT INTO #r SELECT 'metrica_receita_expedida_1997', RTRIM(CategoryName), 'm1', CategorySales FROM dbo.[Category Sales for 1997];
    INSERT INTO #r SELECT 'metrica_receita_encomendada_1997', RTRIM(CategoryName), 'm1', SUM(ProductSales) FROM dbo.[Sales by Category] GROUP BY RTRIM(CategoryName);

    SELECT caso, chave, metrica, valor, @lote AS _lote FROM #r;
END;
GO

-- 5. Utilizador do Data Factory, só com o necessário.
--    Troca a palavra-passe aqui, corre, e NÃO guardes o ficheiro com ela.
IF SUSER_ID('adf_leitor') IS NULL CREATE LOGIN adf_leitor WITH PASSWORD = '<PALAVRA-PASSE-FORTE>';
IF USER_ID('adf_leitor') IS NULL CREATE USER adf_leitor FOR LOGIN adf_leitor;
GRANT SELECT, VIEW CHANGE TRACKING ON SCHEMA::dbo TO adf_leitor;
GRANT EXECUTE ON SCHEMA::ctl TO adf_leitor;
GO
EXEC ctl.usp_plano @ambiente = 'teste', @completo = 1;   -- deve devolver 22 linhas
DELETE FROM ctl.lotes WHERE ambiente = 'teste';
