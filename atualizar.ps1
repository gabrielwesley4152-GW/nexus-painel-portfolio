# Atualiza o Painel Nexus num PC onde ele JA esta instalado e rodando.
# Mantem config.ini e senhas. Rode no PowerShell COMO ADMINISTRADOR, de dentro da pasta nova:
#   powershell -ExecutionPolicy Bypass -File .\atualizar.ps1

$ErrorActionPreference = 'Stop'

# 1. descobre o usuario do painel pela tarefa ja instalada
$tarefa = Get-ScheduledTask -TaskName 'Nexus Painel' -ErrorAction SilentlyContinue
if (-not $tarefa) { throw 'Tarefa "Nexus Painel" nao encontrada. Este PC ainda nao tem o painel: use o instalar.ps1.' }
$usuario = $tarefa.Principal.UserId
Write-Host "Usuario do painel: $usuario"

# 2. reinstala (copia os scripts novos, mantem config.ini, reaplica tarefa e politicas do Edge)
& "$PSScriptRoot\instalar.ps1" -Usuario $usuario

# 3. fecha a versao antiga: script e Edge do painel (o Chrome da tela de trabalho fica aberto)
Get-CimInstance Win32_Process -Filter "Name like 'AutoHotkey%'" |
    Where-Object { $_.CommandLine -like '*NexusPainel.ahk*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Add-Type -Namespace NP -Name W -MemberDefinition '[DllImport("user32.dll")] public static extern bool ClipCursor(System.IntPtr r);'
[NP.W]::ClipCursor([IntPtr]::Zero) | Out-Null
Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" |
    Where-Object { $_.CommandLine -like '*NexusPainel\perfil-edge*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Write-Host 'Versao antiga encerrada.'

# 4. inicia a nova (faz login de novo e abre o modo TV com as regras novas)
Start-Sleep -Seconds 2
Start-ScheduledTask -TaskName 'Nexus Painel'
Write-Host 'Painel reiniciado com a versao nova. Em ~20 s o modo TV volta na 2a tela.' -ForegroundColor Green
