/* 02 · Change Data Capture. NÃO funciona na edição Express.
   Instala a edição gratuita SQL Server 2025 Standard Developer (só para desenvolvimento e testes) numa segunda instância,
   por exemplo DEV2025, importa lá a pubsdb e confirma que o SQL Server Agent está ligado.
   Precisas de ser sysadmin para ativar o CDC na base de dados. */
IF SERVERPROPERTY('EngineEdition') = 4
BEGIN
    RAISERROR ('Esta instância é Express: o CDC não está disponível. Muda para a instância Developer.', 16, 1);
    SET NOEXEC ON;
END;
GO
ALTER DATABASE CURRENT SET ALLOW_SNAPSHOT_ISOLATION ON;
IF (SELECT is_cdc_enabled FROM sys.databases WHERE database_id = DB_ID()) = 0 EXEC sys.sp_cdc_enable_db;
GO
-- Uma captura por tabela com chave primária. O nome da captura é o nome da tabela na Bronze (config/contrato.yml).
DECLARE @t TABLE (origem SYSNAME, captura SYSNAME);
INSERT INTO @t VALUES
 (N'Categories', N'nw_categories'), (N'Customers', N'nw_customers'), (N'Employees', N'nw_employees'),
 (N'EmployeeTerritories', N'nw_employee_territories'), (N'Orders', N'nw_orders'), (N'Order Details', N'nw_order_details'),
 (N'Products', N'nw_products'), (N'Region', N'nw_region'), (N'Shippers', N'nw_shippers'), (N'Suppliers', N'nw_suppliers'),
 (N'Territories', N'nw_territories'), (N'authors', N'pubs_authors'), (N'publishers', N'pubs_publishers'),
 (N'pub_info', N'pubs_pub_info'), (N'titles', N'pubs_titles'), (N'titleauthor', N'pubs_titleauthor'), (N'stores', N'pubs_stores'),
 (N'sales', N'pubs_sales'), (N'jobs', N'pubs_jobs'), (N'employee', N'pubs_employee');

DECLARE @origem SYSNAME, @captura SYSNAME;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT origem, captura FROM @t;
OPEN c; FETCH NEXT FROM c INTO @origem, @captura;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF NOT EXISTS (SELECT 1 FROM cdc.change_tables WHERE capture_instance = @captura)
        EXEC sys.sp_cdc_enable_table @source_schema = N'dbo', @source_name = @origem, @role_name = NULL,
             @capture_instance = @captura, @supports_net_changes = 1;
    FETCH NEXT FROM c INTO @origem, @captura;
END;
CLOSE c; DEALLOCATE c;
GO
SELECT capture_instance, start_lsn FROM cdc.change_tables ORDER BY capture_instance;
SET NOEXEC OFF;
