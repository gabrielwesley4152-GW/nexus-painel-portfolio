# Instala o Painel Nexus: copia os arquivos para C:\NexusPainel e cria a tarefa agendada.
# Rode no PowerShell COMO ADMINISTRADOR, no PC do painel.
#   powershell -ExecutionPolicy Bypass -File .\instalar.ps1 -Usuario NOMEDOUSUARIO
# -Usuario = conta do Windows que fica logada no PC do painel (padrao: usuario atual)

param(
    [string]$Usuario = "$env:USERDOMAIN\$env:USERNAME",
    [string]$Destino = 'C:\NexusPainel',
    # nao aplica as politicas do Edge (login automatico/sincronizacao/avisos)
    [switch]$SemPoliticasEdge
)

$ErrorActionPreference = 'Stop'

# 1. AutoHotkey v2
$ahk = @(
    "$env:ProgramFiles\AutoHotkey\v2\AutoHotkey64.exe",
    "$env:ProgramFiles\AutoHotkey\AutoHotkey64.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $ahk) { throw 'AutoHotkey v2 nao encontrado. Instale primeiro (autohotkey.com, versao v2).' }
Write-Host "AutoHotkey: $ahk"

# 2. Copia os arquivos (mantem o config.ini ja existente no destino)
New-Item -ItemType Directory -Force $Destino | Out-Null
Copy-Item "$PSScriptRoot\NexusPainel.ahk", "$PSScriptRoot\identificar-monitores.ahk", "$PSScriptRoot\login-nexus.ps1" $Destino -Force
if (-not (Test-Path "$Destino\config.ini")) {
    Copy-Item "$PSScriptRoot\config.ini" $Destino
} else {
    Write-Host 'config.ini ja existe no destino, mantido.'
}

# 3. Usuarios comuns so podem LER a pasta (ninguem altera o script)
#    (SIDs: 544 = Administradores, S-1-5-18 = SYSTEM, 545 = Usuarios; funciona em Windows PT ou EN)
icacls $Destino /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null

# 4. Tarefa agendada: ao fazer logon (+30s) e repetindo a cada 5 min.
#    Se alguem matar o script, ele volta sozinho em ate 5 min (sem refazer login se o Nexus estiver aberto).
$nome   = 'Nexus Painel'
$acao   = New-ScheduledTaskAction -Execute $ahk -Argument "`"$Destino\NexusPainel.ahk`"" -WorkingDirectory $Destino
$gatilho = New-ScheduledTaskTrigger -AtLogOn -User $Usuario
$gatilho.Delay = 'PT10S'
$gatilho.Repetition = (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)).Repetition
$config = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
            -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
$principal = New-ScheduledTaskPrincipal -UserId $Usuario -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $nome -Action $acao -Trigger $gatilho -Settings $config -Principal $principal -Force | Out-Null
Write-Host "Tarefa '$nome' criada para $Usuario." -ForegroundColor Green

# 5. Politicas do Edge neste PC: sem login automatico com a conta da empresa,
#    sem sincronizacao e sem telas de "novidades"/recomendacoes por cima do painel.
#    (Vale para todo Edge deste PC. Aqui o navegador do dia a dia e o Chrome.)
if (-not $SemPoliticasEdge) {
    $chave = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    New-Item -Path $chave -Force | Out-Null
    $politicas = [ordered]@{
        BrowserSignin                                  = 0  # sem login no navegador
        ImplicitSignInEnabled                          = 0  # nao entra sozinho com a conta do Windows
        NonRemovableProfileEnabled                     = 0
        SyncDisabled                                   = 1  # sem sincronizacao
        HideFirstRunExperience                         = 1  # sem tela de boas-vindas
        AutoImportAtFirstRun                           = 4  # nao importa dados de outro navegador
        ShowRecommendationsEnabled                     = 0  # sem dicas/recomendacoes
        SpotlightExperiencesAndRecommendationsEnabled  = 0
        PromotionalTabsEnabled                         = 0
        EdgeShoppingAssistantEnabled                   = 0
        HubsSidebarEnabled                             = 0
        PasswordManagerEnabled                         = 0  # sem "salvar senha"
        TranslateEnabled                               = 0
        DefaultNotificationsSetting                    = 2  # sites nao mandam notificacao
        DefaultGeolocationSetting                      = 2
        StartupBoostEnabled                            = 0
    }
    foreach ($p in $politicas.GetEnumerator()) {
        New-ItemProperty -Path $chave -Name $p.Key -Value $p.Value -PropertyType DWord -Force | Out-Null
    }
    Write-Host 'Politicas do Edge aplicadas (sem login automatico, sincronizacao e avisos).' -ForegroundColor Green
}
Write-Host 'Proximo passo: logado como esse usuario, rode cadastrar-senhas.ps1 e edite C:\NexusPainel\config.ini (Url).'
