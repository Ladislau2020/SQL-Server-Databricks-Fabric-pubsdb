// Cria tudo o que o projeto precisa no Azure, menos o workspace Databricks e a capacidade Fabric.
//   az deployment group what-if -g rg-pubsdb -f infra/main.bicep -p emailAlertas=<o-teu-email>    (ensaio, não cria nada)
//   az deployment group create  -g rg-pubsdb -f infra/main.bicep -p emailAlertas=<o-teu-email>
// A palavra-passe do SQL Server é pedida no terminal e vai direta para o Key Vault. Nunca fica num ficheiro.

param location string = resourceGroup().location
param prefixo string = 'pubsdb'
param servidorSql string = 'localhost\\SQLEXPRESS'
param baseDados string = 'pubsdb'
param utilizadorSql string = 'adf_leitor'
param emailAlertas string
@description('Ambiente que o agendamento diário alimenta')
@allowed(['dev', 'prod'])
param ambienteDiario string = 'dev'
@secure()
param palavraPasseSql string

var sufixo = uniqueString(resourceGroup().id)
var etiquetas = { projeto: 'pubsdb-lakehouse' }
var keyVaultSecretsUser = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4633458b-17de-408a-b874-0445c86b69e6')
var storageBlobDataContributor = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')

// ---------- Armazenamento ----------
resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: take('st${prefixo}${sufixo}', 24)
  location: location
  tags: etiquetas
  sku: { name: 'Standard_LRS' }
  kind: 'StorageV2'
  properties: {
    isHnsEnabled: true
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false // só identidades, nunca chaves
  }
}

resource blob 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storage
  name: 'default'
}

resource contentores 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = [for nome in ['landing', 'lakehouse']: {
  parent: blob
  name: nome
}]

// Identidade com que o Unity Catalog lê e escreve no armazenamento
resource conector 'Microsoft.Databricks/accessConnectors@2023-05-01' = {
  name: 'dbac-${prefixo}'
  location: location
  tags: etiquetas
  identity: { type: 'SystemAssigned' }
  properties: {}
}

// ---------- Key Vault: só para o Data Factory ----------
resource cofre 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: take('kv-${prefixo}-${sufixo}', 24)
  location: location
  tags: etiquetas
  properties: {
    tenantId: subscription().tenantId
    sku: { family: 'A', name: 'standard' }
    enableRbacAuthorization: true
    softDeleteRetentionInDays: 7
  }
}

resource segredoSql 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: cofre
  name: 'sql-adf-leitor'
  properties: { value: palavraPasseSql }
}

// ---------- Data Factory ----------
resource adf 'Microsoft.DataFactory/factories@2018-06-01' = {
  name: 'adf-${prefixo}-${sufixo}'
  location: location
  tags: etiquetas
  identity: { type: 'SystemAssigned' }
}

resource runtime 'Microsoft.DataFactory/factories/integrationRuntimes@2018-06-01' = {
  parent: adf
  name: 'shir-local'
  properties: { type: 'SelfHosted' }
}

resource ligacaoCofre 'Microsoft.DataFactory/factories/linkedservices@2018-06-01' = {
  parent: adf
  name: 'ls_keyvault'
  properties: any({
    type: 'AzureKeyVault'
    typeProperties: { baseUrl: cofre.properties.vaultUri } // sem credencial: usa a identidade da factory
  })
}

resource ligacaoSql 'Microsoft.DataFactory/factories/linkedservices@2018-06-01' = {
  parent: adf
  name: 'ls_sqlserver'
  properties: any({
    type: 'SqlServer'
    version: '2.0'
    typeProperties: {
      server: servidorSql
      database: baseDados
      encrypt: 'mandatory'
      trustServerCertificate: true // o certificado de um SQL Server local é autoassinado
      authenticationType: 'SQL'
      userName: utilizadorSql
      password: {
        type: 'AzureKeyVaultSecret'
        store: { referenceName: ligacaoCofre.name, type: 'LinkedServiceReference' }
        secretName: segredoSql.name
      }
      pooling: false
    }
    connectVia: { referenceName: runtime.name, type: 'IntegrationRuntimeReference' }
  })
}

resource ligacaoAdls 'Microsoft.DataFactory/factories/linkedservices@2018-06-01' = {
  parent: adf
  name: 'ls_adls'
  properties: any({
    type: 'AzureBlobFS'
    typeProperties: { url: storage.properties.primaryEndpoints.dfs } // sem credencial: usa a identidade da factory
  })
}

resource dsSql 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: adf
  name: 'ds_sqlserver'
  properties: any({
    type: 'SqlServerTable'
    linkedServiceName: { referenceName: ligacaoSql.name, type: 'LinkedServiceReference' }
    typeProperties: {}
  })
}

resource dsLanding 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: adf
  name: 'ds_landing'
  properties: any({
    type: 'Parquet'
    linkedServiceName: { referenceName: ligacaoAdls.name, type: 'LinkedServiceReference' }
    parameters: { pasta: { type: 'string' }, ficheiro: { type: 'string' } }
    typeProperties: {
      compressionCodec: 'snappy'
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'landing'
        folderPath: { value: '@dataset().pasta', type: 'Expression' }
        fileName: { value: '@dataset().ficheiro', type: 'Expression' }
      }
    }
  })
}

resource pipeline 'Microsoft.DataFactory/factories/pipelines@2018-06-01' = {
  parent: adf
  name: 'pl_pubsdb_landing'
  properties: any(loadJsonContent('../adf/pipeline.json').properties)
  dependsOn: [dsSql, dsLanding]
}

// Nasce parado. Só o ligas quando tudo funcionar à mão.
resource agendamento 'Microsoft.DataFactory/factories/triggers@2018-06-01' = {
  parent: adf
  name: 'tr_diario'
  properties: any({
    type: 'ScheduleTrigger'
    typeProperties: {
      recurrence: { frequency: 'Day', interval: 1, startTime: '2027-01-01T07:00:00', timeZone: 'GMT Standard Time' }
    }
    pipelines: [
      {
        pipelineReference: { referenceName: pipeline.name, type: 'PipelineReference' }
        parameters: { ambiente: ambienteDiario, completo: false }
      }
    ]
  })
}

// ---------- Permissões ----------
resource adfEscreve 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storage.id, adf.id, storageBlobDataContributor)
  scope: storage
  properties: { principalId: adf.identity.principalId, principalType: 'ServicePrincipal', roleDefinitionId: storageBlobDataContributor }
}

resource databricksEscreve 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storage.id, conector.id, storageBlobDataContributor)
  scope: storage
  properties: { principalId: conector.identity.principalId, principalType: 'ServicePrincipal', roleDefinitionId: storageBlobDataContributor }
}

resource adfLeSegredo 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(cofre.id, adf.id, keyVaultSecretsUser)
  scope: cofre
  properties: { principalId: adf.identity.principalId, principalType: 'ServicePrincipal', roleDefinitionId: keyVaultSecretsUser }
}

// ---------- Alerta: a pipeline falhou ----------
resource grupo 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: 'ag-${prefixo}'
  location: 'global'
  tags: etiquetas
  properties: {
    groupShortName: take(prefixo, 12)
    enabled: true
    emailReceivers: [{ name: 'equipa', emailAddress: emailAlertas, useCommonAlertSchema: true }]
  }
}

resource alerta 'Microsoft.Insights/metricAlerts@2018-03-01' = {
  name: 'al-${prefixo}-pipeline-falhou'
  location: 'global'
  tags: etiquetas
  properties: {
    severity: 2
    enabled: true
    scopes: [adf.id]
    evaluationFrequency: 'PT15M'
    windowSize: 'PT15M'
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
      allOf: [
        { name: 'falhas', criterionType: 'StaticThresholdCriterion', metricName: 'PipelineFailedRuns', operator: 'GreaterThan', threshold: 0, timeAggregation: 'Total' }
      ]
    }
    actions: [{ actionGroupId: grupo.id }]
  }
}

output storageAccount string = storage.name
output dataFactory string = adf.name
output accessConnectorId string = conector.id
output landingDev string = 'abfss://landing@${storage.name}.dfs.${environment().suffixes.storage}/dev'
output landingProd string = 'abfss://landing@${storage.name}.dfs.${environment().suffixes.storage}/prod'
