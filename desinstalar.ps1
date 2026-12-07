# Remove o Painel Nexus deste PC.
# Rode no PowerShell COMO ADMINISTRADOR:
#   powershell -ExecutionPolicy Bypass -File .\desinstalar.ps1
# Opcoes:
#   -ManterSenhas      nao apaga Nexus_Dia / Nexus_Noite / Nexus_TI
#   -RemoverAutoHotkey tambem desinstala o AutoHotkey

param(
    [string]$Destino = 'C:\NexusPainel',
    [switch]$ManterSenhas,
    [switch]$RemoverAutoHotkey
)

function Ok($m)  { Write-Host "  OK  $m" -ForegroundColor Green }
function Aviso($m) { Write-Host "  --  $m" -ForegroundColor Yellow }

Write-Host 'Desinstalando o Painel Nexus...' -ForegroundColor Cyan

# 1. tarefa agendada
if (Get-ScheduledTask -TaskName 'Nexus Painel' -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName 'Nexus Painel' -Confirm:$false
    Ok 'Tarefa agendada removida'
} else { Aviso 'Tarefa agendada nao existia' }

# 2. script rodando (solta o mouse e a 2a tela)
$ahk = Get-CimInstance Win32_Process -Filter "Name like 'AutoHotkey%'" |
       Where-Object { $_.CommandLine -like '*NexusPainel.ahk*' }
foreach ($p in $ahk) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
Add-Type -Namespace NP -Name W -MemberDefinition '[DllImport("user32.dll")] public static extern bool ClipCursor(System.IntPtr r);'
[NP.W]::ClipCursor([IntPtr]::Zero) | Out-Null
Ok 'Script encerrado e mouse liberado'

# 3. Edge do painel e Chrome da tela de trabalho (so os perfis do painel)
Get-CimInstance Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe'" |
    Where-Object { $_.CommandLine -like '*NexusPainel\perfil-*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Ok 'Janelas do Nexus abertas pelo painel fechadas'

# 4. pasta de instalacao
if (Test-Path $Destino) {
    Remove-Item $Destino -Recurse -Force
    Ok "Pasta $Destino removida"
} else { Aviso "Pasta $Destino nao existia" }

# 5. dados de cada usuario (log, estado, perfis do navegador)
Start-Sleep -Seconds 2
Get-ChildItem 'C:\Users' -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $d = Join-Path $_.FullName 'AppData\Local\NexusPainel'
    if (Test-Path $d) {
        Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path $d) { Aviso "Nao consegui apagar tudo em $d (feche o Edge/Chrome e apague a mao)" }
        else { Ok "Dados removidos: $d" }
    }
}

# 6. senhas (do usuario que esta rodando este script)
if (-not $ManterSenhas) {
    foreach ($n in 'Nexus_Dia', 'Nexus_Noite', 'Nexus_TI') {
        cmdkey /delete:$n 2>$null | Out-Null
    }
    Ok "Senhas Nexus_* removidas do usuario $env:USERNAME"
    Aviso 'Se as senhas foram cadastradas em OUTRO usuario do Windows, entre nele e rode: cmdkey /delete:Nexus_Dia (e Nexus_Noite, Nexus_TI)'
}

# 7. politicas do Edge criadas pelo instalar.ps1
$chave = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
$nomes = 'BrowserSignin','ImplicitSignInEnabled','NonRemovableProfileEnabled','SyncDisabled',
         'HideFirstRunExperience','AutoImportAtFirstRun','ShowRecommendationsEnabled',
         'SpotlightExperiencesAndRecommendationsEnabled','PromotionalTabsEnabled',
         'EdgeShoppingAssistantEnabled','HubsSidebarEnabled','PasswordManagerEnabled',
         'TranslateEnabled','DefaultNotificationsSetting','DefaultGeolocationSetting','StartupBoostEnabled'
if (Test-Path $chave) {
    foreach ($n in $nomes) { Remove-ItemProperty -Path $chave -Name $n -ErrorAction SilentlyContinue }
    if (-not (Get-Item $chave).Property) { Remove-Item $chave -ErrorAction SilentlyContinue }
    Ok 'Politicas do Edge do painel removidas'
}

# 8. AutoHotkey (opcional)
if ($RemoverAutoHotkey) {
    $un = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue |
          Get-ItemProperty | Where-Object { $_.DisplayName -like 'AutoHotkey*' } | Select-Object -First 1
    if ($un -and $un.UninstallString) {
        Start-Process cmd.exe -ArgumentList "/c $($un.UninstallString)" -Wait
        Ok 'Desinstalador do AutoHotkey executado'
    } else { Aviso 'AutoHotkey nao encontrado no Painel de Controle' }
}

Write-Host 'Pronto.' -ForegroundColor Cyan
Write-Host 'Lembrete: se configurou o Autologon, desative-o rodando o Autologon de novo e clicando em Disable.'
