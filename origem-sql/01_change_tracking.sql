/* 01 · Change Tracking: funciona em todas as edições, incluindo a Express.
   Precisas de ser db_owner. O extrator entra com a tua conta do Windows. */
ALTER DATABASE CURRENT SET ALLOW_SNAPSHOT_ISOLATION ON;
GO
IF NOT EXISTS (SELECT 1 FROM sys.change_tracking_databases WHERE database_id = DB_ID())
    ALTER DATABASE CURRENT SET CHANGE_TRACKING = ON (CHANGE_RETENTION = 14 DAYS, AUTO_CLEANUP = ON);
GO
-- Ativa em todas as tabelas com chave primária que ainda não o tenham
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'ALTER TABLE dbo.' + QUOTENAME(t.name) + N' ENABLE CHANGE_TRACKING;' + CHAR(10)
FROM sys.tables t
WHERE t.schema_id = SCHEMA_ID('dbo') AND OBJECTPROPERTY(t.object_id, 'TableHasPrimaryKey') = 1
  AND NOT EXISTS (SELECT 1 FROM sys.change_tracking_tables c WHERE c.object_id = t.object_id);
PRINT @sql;
EXEC sys.sp_executesql @sql;
GO
SELECT t.name AS tabela, CASE WHEN c.object_id IS NULL THEN 'sem Change Tracking' ELSE 'ativo' END AS estado
FROM sys.tables t LEFT JOIN sys.change_tracking_tables c ON c.object_id = t.object_id ORDER BY estado, tabela;
