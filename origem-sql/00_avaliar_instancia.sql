/* 00 · Avaliar a origem antes de migrar. Não altera nada. Corre no SSMS, na base de dados pubsdb. */

-- 1. Que edição é esta e o que permite? Express: Change Tracking sim, CDC não, SQL Server Agent não.
SELECT SERVERPROPERTY('Edition') AS edicao, SERVERPROPERTY('ProductVersion') AS versao,
       CASE WHEN SERVERPROPERTY('EngineEdition') = 4 THEN 'Não: usa Change Tracking, ou a edição Developer' ELSE 'Sim' END AS permite_cdc,
       DATABASEPROPERTYEX(DB_NAME(), 'Collation') AS collation_da_base;

-- 2. Tabelas, linhas e chave primária. Sem chave primária não há Change Tracking.
SELECT t.name AS tabela, SUM(p.rows) AS linhas,
       CASE WHEN OBJECTPROPERTY(t.object_id, 'TableHasPrimaryKey') = 1 THEN 'sim' ELSE 'NÃO' END AS chave_primaria
FROM sys.tables t JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
GROUP BY t.name, t.object_id ORDER BY linhas DESC;

-- 3. Colunas que dão trabalho: imagens, tipos antigos e dinheiro calculado com REAL
SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE FROM INFORMATION_SCHEMA.COLUMNS
WHERE DATA_TYPE IN ('image', 'text', 'ntext', 'real', 'float') ORDER BY DATA_TYPE, TABLE_NAME;

-- 4. Lógica que vive na base de dados
SELECT type_desc, COUNT(*) AS quantos FROM sys.objects WHERE type IN ('P', 'V', 'TR', 'FN', 'IF', 'TF') AND is_ms_shipped = 0 GROUP BY type_desc;

-- 5. A pergunta que dá origem ao projeto: quanto vendemos em 1997?
SELECT 'por data de expedição' AS definicao, SUM(CategorySales) AS vendas_1997 FROM dbo.[Category Sales for 1997]
UNION ALL SELECT 'por data de encomenda', SUM(ProductSales) FROM dbo.[Sales by Category];
