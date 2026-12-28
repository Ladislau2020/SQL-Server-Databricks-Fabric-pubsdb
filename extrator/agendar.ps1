# Agenda o extrator no Windows. A edição Express não tem SQL Server Agent, por isso usamos o Agendador de Tarefas.
# Corre uma vez, no PowerShell:  .\agendar.ps1 -Hora 07:00
param([string]$Hora = "07:00", [string]$Python = "python")

$acao = New-ScheduledTaskAction -Execute $Python -Argument "extrair.py" -WorkingDirectory $PSScriptRoot
$quando = New-ScheduledTaskTrigger -Daily -At $Hora
$opcoes = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
Register-ScheduledTask -TaskName "pubsdb-extrator" -Action $acao -Trigger $quando -Settings $opcoes -Force
Write-Host "Agendado para as $Hora. Para remover: Unregister-ScheduledTask -TaskName pubsdb-extrator"
