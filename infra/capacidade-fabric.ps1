# Liga e desliga a capacidade F2. Uma capacidade em pausa não cobra computação.
#   .\capacidade-fabric.ps1 -Acao ligar -Minutos 90     liga e desliga sozinha ao fim de 90 minutos
#   .\capacidade-fabric.ps1 -Acao desligar
#   .\capacidade-fabric.ps1 -Acao estado
param(
    [Parameter(Mandatory)][ValidateSet("ligar", "desligar", "estado")][string]$Acao,
    [string]$Grupo = "rg-pubsdb", [string]$Capacidade = "fabricpubsdb", [int]$Minutos = 0
)
$ErrorActionPreference = "Stop"
$sub = az account show --query id -o tsv
if (-not $sub) { throw "Faz primeiro: az login" }
$url = "https://management.azure.com/subscriptions/$sub/resourceGroups/$Grupo/providers/Microsoft.Fabric/capacities/$Capacidade"
$api = "api-version=2023-11-01"

function Estado { az rest --method get --url "$url`?$api" --query properties.state -o tsv }
function Mudar($verbo) {
    az rest --method post --url "$url/$verbo`?$api" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "O pedido '$verbo' falhou. Confirma no portal do Azure." }
}

switch ($Acao) {
    "estado"   { Estado }
    "desligar" { Mudar "suspend"; Write-Host "Pedido de pausa enviado. Confirma com -Acao estado." }
    "ligar"    {
        Mudar "resume"; Write-Host "Capacidade a ligar."
        if ($Minutos -gt 0) {
            Write-Host "Desliga-se às $((Get-Date).AddMinutes($Minutos).ToString('HH:mm')). Não feches esta janela."
            try { Start-Sleep -Seconds ($Minutos * 60) } finally { Mudar "suspend"; Write-Host "Pausa pedida. Confirma com -Acao estado." }
        }
    }
}
