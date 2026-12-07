; =====================================================================
;  Nexus Painel - abre o Nexus na 2a tela, faz login por turno e
;  trava a 2a tela para ninguem mexer.
;  Requer AutoHotkey v2 (64 bits).
;
;  Atalhos do TI:
;    Ctrl+Alt+Shift+F12  -> pede a senha do TI e destrava (por X minutos)
;    Ctrl+Alt+Shift+F11  -> trava de novo na hora (so quando destravado)
;    Ctrl+Alt+Shift+F10  -> refaz o login agora (so quando destravado)
;    Ctrl+Alt+Shift+F9   -> encerra o script (so quando destravado)
; =====================================================================
#Requires AutoHotkey v2.0 64-bit
#SingleInstance Force
#NoTrayIcon
Persistent
CoordMode "Mouse", "Screen"
SetTitleMatchMode 2

; Coordenadas em pixels reais, mesmo com escala (125%, 150%) diferente por monitor
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")

global CFG_FILE   := A_ScriptDir "\config.ini"
global STATE_DIR  := EnvGet("LOCALAPPDATA") "\NexusPainel"
global STATE_FILE := STATE_DIR "\estado.ini"
global LOG_FILE   := STATE_DIR "\nexus-painel.log"
DirCreate STATE_DIR

global Cfg := LerConfig()
global Bloqueado := false
global FimDesbloqueio := 0
global Overlay := 0
global Painel := 0          ; {L,T,R,B} do monitor do painel
global Usuario := 0         ; {L,T,R,B} do monitor que as pessoas usam
global NexusHwnd := 0
global NexusPids := Map()   ; processos do Edge do painel (qualquer janela deles = Nexus)
global EmLogin := false
global JaAvisado := Map()   ; janelas ja registradas no log pela limpeza da 2a tela
global UltimaTentativa := 0

OnMessage 0x7E, MudouTela   ; WM_DISPLAYCHANGE (monitor ligado/desligado, resolucao)
SetTimer Iniciar, -100      ; deixa os atalhos ativos antes da rotina comecar
return

; ---------------------------------------------------------------------
;  ROTINA PRINCIPAL
; ---------------------------------------------------------------------
Iniciar() {
    global NexusHwnd
    Log("==== Script iniciado (usuario Windows: " A_UserName ")")

    ; espera a 2a tela aparecer (TV pode ligar depois do PC)
    while !DetectarMonitores() {
        Log("Segundo monitor nao encontrado, tentando de novo em 10s")
        Sleep 10000
    }

    hwnd := AcharJanelaNexus()
    if hwnd {
        ; script foi reiniciado (ex.: alguem fechou), Nexus continua aberto
        Log("Nexus ja estava aberto, so travando a tela")
        NexusHwnd := hwnd
        AtualizarPidsNexus()
        Bloquear()
    } else {
        RotinaLogin()
    }
    ; Chrome da tela de trabalho: abre 1 vez por entrada no Windows
    ; (se o script for reiniciado depois, nao abre de novo nem derruba quem esta usando)
    sessao := MarcaDaSessao()
    if (IniRead(STATE_FILE, "Estado", "ChromeSessao", "") != sessao) {
        AbrirTelaTrabalho()
        IniWrite sessao, STATE_FILE, "Estado", "ChromeSessao"
    }

    SetTimer Vigia, 250
    SetTimer LimparPainel, 500
    SetTimer ChecarVirada, 30000
    SetTimer ChecarNexusAberto, 15000
}

RotinaLogin() {
    global NexusHwnd, EmLogin, UltimaTentativa
    EmLogin := true
    UltimaTentativa := A_TickCount
    Destravar_Interno()                       ; precisa do mouse livre para clicar na 2a tela
    IniWrite "", STATE_FILE, "Estado", "Turno"

    turno := TurnoAtual()
    Log("Iniciando login do turno: " turno)

    FecharNexus()
    hwnd := AbrirNexus()
    ok := false
    if hwnd {
        r := (Cfg.ModoLogin = "teclado") ? -1 : FazerLoginNavegador(turno)
        if (r = 0) {
            ok := true                         ; logou e ja esta no modo TV, mesma janela
        } else if (r = 10 || r = 11 || r = 2) {
            ok := false                        ; login recusado/sem credencial: tenta de novo em 5 min
        } else {
            if (r != -1)
                Log("Login pelo navegador indisponivel (codigo " r "), usando o metodo de digitar")
            ok := FazerLogin(hwnd, turno)
            if ok
                hwnd := IrParaTelaPainel(hwnd)
        }
        if ok {
            try {
                PassosExtras(hwnd)
            } catch as e {
                Log("Erro nos passos extras: " e.Message)
            }
            IniWrite turno, STATE_FILE, "Estado", "Turno"
            Log("Login do turno " turno " concluido")
        }
    }
    NexusHwnd := hwnd
    AtualizarPidsNexus()
    VoltarMouseParaUsuario()
    EmLogin := false
    Bloquear()
    return ok
}

; =====================================================================
;  PASSOS EXTRAS DEPOIS DO LOGIN  >>> PERSONALIZE AQUI <<<
;  Roda com o Nexus ativo e o mouse ainda livre.
;  ClicarNoPainel(x, y) -> x/y em pixels contados do canto superior
;  esquerdo da 2a tela. Exemplos (tire o ";" para usar):
; =====================================================================
PassosExtras(hwnd) {
    ; Sleep 3000                        ; espera a tela inicial carregar
    ; ClicarNoPainel(150, 80)           ; clica num menu
    ; Sleep 2000
    ; ClicarNoPainel(400, 300)          ; clica num botao/relatorio
    ; GarantirAtivo(hwnd), Send("{F5}") ; atualiza a pagina
}

; ---------------------------------------------------------------------
;  EDGE / NEXUS
; ---------------------------------------------------------------------
AbrirNexus() {
    w := Painel.R - Painel.L, h := Painel.B - Painel.T
    ; perfil novo ja sem "Salvar senha?" (o balao atrapalhava a troca para o modo TV)
    try {
        DirCreate Cfg.Perfil "\Default"
        ; sem "salvar senha", sem notificacoes e sem pedidos de permissao do site
        FileAppend '{"credentials_enable_service":false,"translate":{"enabled":false},'
                 . '"profile":{"password_manager_enabled":false,"default_content_setting_values":'
                 . '{"notifications":2,"geolocation":2,"media_stream_mic":2,"media_stream_camera":2,"popups":2}}}'
                 , Cfg.Perfil "\Default\Preferences", "UTF-8-RAW"
    }
    args := '--user-data-dir="' Cfg.Perfil '"'
          . ' --app="' Cfg.Url '"'
          . ' --no-first-run --no-default-browser-check'
          . ' --disable-session-crashed-bubble --disable-features=Translate'
          . ' --disable-notifications --deny-permission-prompts --disable-sync --no-pings'
          . (Cfg.ModoLogin = "teclado" ? '' : ' --remote-debugging-port=' Cfg.PortaDebug)
          . ' --window-position=' Painel.L ',' Painel.T
          . ' --window-size=' w ',' h
    pid := 0
    try {
        Run '"' Cfg.EdgeExe '" ' args, , , &pid
    } catch as e {
        Log("Nao consegui abrir o Edge (" Cfg.EdgeExe "): " e.Message)
        return 0
    }

    hwnd := 0
    Loop 120 {                                 ; ate 30s
        Sleep 250
        hwnd := JanelaPrincipalDoPid(pid)
        if (!hwnd && Mod(A_Index, 8) = 0)      ; a cada 2s procura tambem pelo perfil
            hwnd := AcharJanelaNexus()
        if hwnd
            break
    }
    if !hwnd {
        Log("A janela do Nexus nao apareceu")
        return 0
    }

    TelaCheiaNoPainel(hwnd)
    Log("Nexus aberto na 2a tela")
    return hwnd
}

; Abre o Nexus na tela de quem trabalha, SEM login (cada pessoa entra com o seu).
; Usa outro perfil do Edge, apagado a cada abertura: nao herda o login do painel
; nem o login de quem usou antes.
AbrirTelaTrabalho() {
    if !Cfg.AbrirTrabalho || (Cfg.UrlTrabalho = "")
        return
    perfil := Cfg.PerfilTrabalho
    exe := Cfg.ChromeExe
    if (exe = "") {
        Log("Chrome nao encontrado, nao abri o Nexus da tela de trabalho")
        return
    }
    SplitPath exe, &exeNome
    ; fecha o que tiver sobrado desse perfil e limpa
    if DirExist(perfil) {
        sobras := PidsDoPerfil(perfil, exeNome)
        for pid in sobras
            try ProcessClose pid
        if sobras.Count
            Sleep 1000
        try DirDelete perfil, true
    }

    w := Usuario.R - Usuario.L, h := Usuario.B - Usuario.T
    alvo := Cfg.ModoAppTrabalho ? '--app="' Cfg.UrlTrabalho '"' : '--new-window "' Cfg.UrlTrabalho '"'
    pidChrome := 0
    try {
        Run '"' exe '" --user-data-dir="' perfil '" ' alvo
            . ' --no-first-run --no-default-browser-check --disable-session-crashed-bubble'
            . ' --window-position=' Usuario.L ',' Usuario.T ' --window-size=' w ',' h, , , &pidChrome
    } catch as e {
        Log("Nao consegui abrir o Nexus da tela de trabalho: " e.Message)
        return
    }
    Loop 80 {                                  ; ate 20s
        Sleep 250
        hw := JanelaPrincipalDoPid(pidChrome)
        if (!hw && Mod(A_Index, 8) = 0) {      ; a cada 2s procura tambem pelo perfil
            pids := PidsDoPerfil(perfil, exeNome)
            for x in WinGetList("ahk_class Chrome_WidgetWin_1 ahk_exe " exeNome)
                try if pids.Has(WinGetPID(x)) && WinGetTitle(x) != "" && EhJanelaPrincipal(x) {
                    hw := x
                    break
                }
        }
        if hw {
            try {
                WinMove Usuario.L, Usuario.T, w, h, hw
                WinMaximize hw
            }
            Log("Nexus (tela de login) aberto na tela de trabalho")
            return
        }
    }
    Log("A janela do Nexus da tela de trabalho nao apareceu")
}

; Depois do login, abre a tela do painel (ex.: modo TV) numa janela nova do
; mesmo perfil (o login fica no localStorage, entao ela ja abre logada)
; e fecha a janela do login.
IrParaTelaPainel(hwndLogin) {
    if (Cfg.UrlPainel = "")
        return hwndLogin
    Sleep Cfg.EsperaAposLogin * 1000
    try {
        Run '"' Cfg.EdgeExe '" --user-data-dir="' Cfg.Perfil '" --app="' Cfg.UrlPainel '"'
            . ' --window-position=' Painel.L ',' Painel.T
    } catch as e {
        Log("Nao consegui abrir a tela do painel: " e.Message)
        return hwndLogin
    }
    ; a janela nova abre no mesmo processo do Edge da janela de login
    pidEdge := 0
    try pidEdge := WinGetPID(hwndLogin)
    novo := 0
    Loop 80 {                                  ; ate 20s
        Sleep 250
        novo := JanelaPrincipalDoPid(pidEdge, hwndLogin)
        if (!novo && Mod(A_Index, 8) = 0) {
            for h in JanelasNexus()
                if (h != hwndLogin) {
                    novo := h
                    break
                }
        }
        if novo
            break
    }
    if !novo {
        Log("A janela da tela do painel nao apareceu, mantendo a do login")
        return hwndLogin
    }
    EsperarPagina(novo, 15)
    try WinClose hwndLogin
    Sleep 300
    if !WinExist(novo)                       ; janela trocou: procura de novo
        novo := AcharJanelaNexus()
    if !novo {
        Log("A janela do modo TV sumiu depois de abrir")
        return 0
    }
    if !TelaCheiaNoPainel(novo)
        Log("Nao consegui colocar o modo TV em tela cheia na 2a tela")
    Log("Tela do painel aberta: " Cfg.UrlPainel)
    return novo
}

; garante que a janela esta na 2a tela e coloca em tela cheia
TelaCheiaNoPainel(hwnd) {
    try {
        WinRestore hwnd
        WinMove Painel.L, Painel.T, Painel.R - Painel.L, Painel.B - Painel.T, hwnd
    } catch {
        return false
    }
    if !GarantirAtivo(hwnd)
        return false
    Sleep 300
    Send "{F11}"
    Sleep 500
    return true
}

FazerLogin(hwnd, turno) {
    credNome := (turno = "Dia") ? Cfg.CredDia : Cfg.CredNoite
    cred := LerCredencial(credNome)
    if !cred {
        Log("Credencial '" credNome "' nao cadastrada no Gerenciador de Credenciais")
        return false
    }

    if !EsperarPagina(hwnd, Cfg.EsperaPagina)
        Log("Pagina de login demorou mais de " Cfg.EsperaPagina "s, tentando assim mesmo")
    if !WinExist(hwnd)
        return false

    if (Cfg.ClicarUsuarioX || Cfg.ClicarUsuarioY)
        ClicarNoPainel(Cfg.ClicarUsuarioX, Cfg.ClicarUsuarioY)

    if !GarantirAtivo(hwnd)
        return Falhou("Nao consegui deixar o Nexus em foco")
    if Cfg.TabsAteUsuario
        Send "{Tab " Cfg.TabsAteUsuario "}"

    ; confere o foco antes de cada digitacao, para nunca digitar senha na janela errada
    if !WinActive(hwnd)
        return Falhou("Foco saiu do Nexus antes do usuario")
    SendText cred.Usuario
    Send "{Tab " Cfg.TabsEntreUsuarioESenha "}"

    if !WinActive(hwnd)
        return Falhou("Foco saiu do Nexus antes da senha")
    SendText cred.Senha
    Send "{Enter}"
    Sleep 1500
    return true
}

; Espera a pagina carregar: o titulo da janela vira o do site (ex.: "NEXUS OEE")
; em vez do endereco. Depois da 1s para a tela terminar de desenhar.
EsperarPagina(hwnd, maxSeg) {
    Loop maxSeg * 4 {
        try {
            ; diferencia maiusculas: o endereco "nexusoee..." nao conta, so o titulo "NEXUS OEE"
            if InStr(WinGetTitle(hwnd), Cfg.TituloPronto, true) {
                ; o titulo aparece antes do formulario ser desenhado
                Sleep Cfg.FolgaAposCarregar
                return true
            }
        }
        Sleep 250
    }
    return false
}

; Janela principal (nao balao) de um processo do navegador
JanelaPrincipalDoPid(pid, exceto := 0) {
    if !pid
        return 0
    for h in WinGetList("ahk_pid " pid " ahk_class Chrome_WidgetWin_1") {
        try {
            if (h != exceto) && (WinGetStyle(h) & 0x10000000) && WinGetTitle(h) != "" && EhJanelaPrincipal(h)
                return h
        }
    }
    return 0
}

; Login "por dentro" do Edge (porta de depuracao local), confirmando que entrou.
; Retorna o codigo de saida do login-nexus.ps1 (0 = ok).
FazerLoginNavegador(turno) {
    credNome := (turno = "Dia") ? Cfg.CredDia : Cfg.CredNoite
    cred := LerCredencial(credNome)
    if !cred {
        Log("Credencial '" credNome "' nao cadastrada no Gerenciador de Credenciais")
        return 2
    }
    ; usuario/senha vao por variavel de ambiente (nao aparecem na linha de comando)
    EnvSet "NEXUS_USER", cred.Usuario
    EnvSet "NEXUS_PASS", cred.Senha
    try {
        r := RunWait('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' A_ScriptDir '\login-nexus.ps1"'
                   . ' -Porta ' Cfg.PortaDebug ' -UrlPainel "' Cfg.UrlPainel '" -Log "' LOG_FILE '"', , "Hide")
    } catch as e {
        Log("Nao consegui rodar login-nexus.ps1: " e.Message)
        r := 99
    }
    EnvSet "NEXUS_USER"
    EnvSet "NEXUS_PASS"
    return r
}

Falhou(msg) {
    Log(msg)
    return false
}

FecharNexus() {
    pids := PidsNexus()
    for pid in pids
        try ProcessClose pid
    Loop 20 {
        if !PidsNexus().Count
            break
        Sleep 250
    }
    ; perfil limpo a cada abertura = sempre comeca deslogado
    if DirExist(Cfg.Perfil) {
        Loop 10 {
            try {
                DirDelete Cfg.Perfil, true
                break
            }
            Sleep 500
        }
    }
}

; Processos msedge.exe que usam o perfil exclusivo do painel
PidsNexus() => PidsDoPerfil(Cfg.Perfil)

PidsDoPerfil(pasta, exeNome := "msedge.exe") {
    pids := Map()
    perfil := StrLower(pasta)
    try {
        for p in ComObjGet("winmgmts:").ExecQuery("SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name='" exeNome "'") {
            try {
                cl := p.CommandLine . ""
                if InStr(StrLower(cl), perfil)
                    pids[p.ProcessId] := true
            }
        }
    }
    return pids
}

AcharJanelaNexus() {
    lista := JanelasNexus()
    return lista.Length ? lista[1] : 0
}

JanelasNexus() {
    lista := []
    pids := PidsNexus()
    if !pids.Count
        return lista
    for hwnd in WinGetList("ahk_class Chrome_WidgetWin_1 ahk_exe msedge.exe") {
        try {
            if pids.Has(WinGetPID(hwnd)) && (WinGetStyle(hwnd) & 0x10000000) && WinGetTitle(hwnd) != ""
                && EhJanelaPrincipal(hwnd)
                lista.Push(hwnd)
        }
    }
    return lista
}

; Ignora baloes/popups do navegador ("Salvar senha?", menus, avisos):
; eles tem "dono" (GW_OWNER) e/ou sao pequenos
EhJanelaPrincipal(hwnd) {
    if DllCall("GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr")   ; GW_OWNER
        return false
    if (WinGetMinMax(hwnd) = -1)        ; minimizada fica 160x28, mas e janela principal
        return true
    WinGetPos , , &w, &h, hwnd
    return (w >= 400 && h >= 300)
}

; ---------------------------------------------------------------------
;  TRAVA DA 2a TELA
; ---------------------------------------------------------------------
Bloquear() {
    global Bloqueado
    if !Painel {
        Log("Sem 2a tela no momento, nada para travar")
        return
    }
    ; seguranca: sem a senha do TI ninguem conseguiria destravar, entao nao trava
    if !LerCredencial(Cfg.CredTI) {
        Log("Credencial do TI '" Cfg.CredTI "' nao cadastrada: trava DESATIVADA ate cadastrar")
        Aviso("Trava desativada: cadastre a senha do TI (" Cfg.CredTI ")")
        return
    }
    CriarOverlay()
    PrenderCursor()
    Bloqueado := true
    Log("2a tela TRAVADA")
}

Destravar_Interno() {
    global Bloqueado
    Bloqueado := false
    SoltarCursor()
    RemoverOverlay()
    if NexusHwnd && WinExist(NexusHwnd) {
        OcultarDaBarra(NexusHwnd, false)
        ; tira o "sempre no topo" para o TI conseguir mexer
        DllCall("SetWindowPos", "Ptr", NexusHwnd, "Ptr", -2, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
    }
}

; Roda a cada 500ms enquanto travado: nada pode ficar na 2a tela alem do Nexus.
;  - balao/aviso do proprio Edge do painel ("salvar senha", permissoes, etc.) -> esconde
;  - janela de outro programa (outro Edge, Chrome, avisos...) -> devolve para a tela principal
LimparPainel() {
    if !Bloqueado || EmLogin || !Painel
        return
    static ignorar := "Progman WorkerW Shell_TrayWnd Shell_SecondaryTrayWnd"
    for hw in WinGetList() {
        try {
            if (hw = NexusHwnd) || (Overlay && hw = Overlay.Hwnd)
                continue
            if InStr(ignorar, WinGetClass(hw))
                continue
            if !(WinGetStyle(hw) & 0x10000000) || !NaTelaDoPainel(hw)
                continue
            titulo := WinGetTitle(hw)
            if EhJanelaNexus(hw) {
                if EhJanelaPrincipal(hw) {
                    ; janela principal do Nexus com outro identificador: passa a ser ela
                    if !(NexusHwnd && WinExist(NexusHwnd)) {
                        global NexusHwnd := hw
                        Log("Janela do Nexus reencontrada")
                    }
                    continue
                }
                DllCall("ShowWindow", "Ptr", hw, "Int", 0)     ; SW_HIDE (balao/popup do Edge)
                AvisarUmaVez(hw, "Aviso do Edge do painel escondido: '" titulo "' (" WinGetClass(hw) ")")
            } else if EhJanelaPrincipal(hw) {
                WinRestore hw
                WinMove Usuario.L + 50, Usuario.T + 50, , , hw
                DllCall("SetWindowPos", "Ptr", hw, "Ptr", -2, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
                AvisarUmaVez(hw, "Janela '" titulo "' apareceu na 2a tela, devolvida para a principal")
            }
        }
    }
}

AvisarUmaVez(hw, msg) {
    if JaAvisado.Has(hw)
        return
    if (JaAvisado.Count > 500)
        JaAvisado.Clear()
    JaAvisado[hw] := true
    Log(msg)
}

; Roda a cada 250ms enquanto travado
Vigia() {
    global FimDesbloqueio
    if !Bloqueado {
        if (FimDesbloqueio && A_TickCount >= FimDesbloqueio && !EmLogin) {
            FimDesbloqueio := 0
            Log("Tempo de desbloqueio do TI acabou")
            Bloquear()
        }
        return
    }

    PrenderCursor()     ; o Windows solta a trava em varias situacoes (Ctrl+Alt+Del, UAC...)

    if NexusHwnd {
        ; Tira o Nexus da barra de tarefas e do Alt+Tab: assim o "Mostrar area de
        ; trabalho" (canto da barra / Win+D / Win+M) nem minimiza ele
        OcultarDaBarra(NexusHwnd, true)
        ; se mesmo assim minimizar, restaura na hora, sem roubar o foco
        try {
            if (WinGetMinMax(NexusHwnd) = -1) {
                DllCall("ShowWindow", "Ptr", NexusHwnd, "Int", 4)   ; SW_SHOWNOACTIVATE
                Log("Nexus foi minimizado, restaurado")
            }
        }
    }

    ; Nexus "sempre no topo" (acima de qualquer janela comum) e a camada acima dele
    if NexusHwnd
        DllCall("SetWindowPos", "Ptr", NexusHwnd, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
    if Overlay
        DllCall("SetWindowPos", "Ptr", Overlay.Hwnd, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)

    ; ninguem pode dar foco a janelas da 2a tela (Alt+Tab, barra de tarefas...)
    hw := WinExist("A")
    if !hw
        return
    ehNexus := (hw = NexusHwnd) || EhJanelaNexus(hw)
    if ehNexus {
        ; Nexus nunca fica com o foco (assim o teclado nao chega nele)
        try WinActivate "ahk_class Shell_TrayWnd"
        return
    }
    if !NaTelaDoPainel(hw) || (Overlay && hw = Overlay.Hwnd)
        return
    ; outra janela foi jogada para a 2a tela (Win+Shift+seta): devolve
    try {
        Log("Janela '" WinGetTitle(hw) "' estava na 2a tela, devolvendo")
        WinRestore hw
        WinMove Usuario.L + 50, Usuario.T + 50,,, hw
    }
}

; ocultar=true: janela vira "ferramenta" (sem barra de tarefas/Alt+Tab, nao e minimizada
; pelo Mostrar area de trabalho). ocultar=false: volta ao normal (para o TI mexer)
OcultarDaBarra(hwnd, ocultar) {
    try {
        ex := WinGetExStyle(hwnd)
        ehFerramenta := (ex & 0x80) != 0          ; WS_EX_TOOLWINDOW
        if (ocultar = ehFerramenta)
            return
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 0)            ; esconde para a barra atualizar
        if ocultar {
            WinSetExStyle "+0x80", hwnd
            WinSetExStyle "-0x40000", hwnd                       ; tira WS_EX_APPWINDOW
        } else {
            WinSetExStyle "-0x80", hwnd
        }
        DllCall("ShowWindow", "Ptr", hwnd, "Int", 8)            ; SW_SHOWNA (sem foco)
    }
}

EhJanelaNexus(hwnd) {
    try return NexusPids.Has(WinGetPID(hwnd))
    return false
}

AtualizarPidsNexus() {
    global NexusPids
    p := PidsNexus()
    if p.Count
        NexusPids := p
}

NaTelaDoPainel(hwnd) {
    if !Painel
        return false
    try {
        WinGetPos &x, &y, &w, &h, hwnd
    } catch {
        return false
    }
    cx := x + w // 2, cy := y + h // 2
    return cx >= Painel.L && cx < Painel.R && cy >= Painel.T && cy < Painel.B
}

CriarOverlay() {
    global Overlay
    if Overlay
        return
    ; janela preta quase invisivel (opacidade 1/255) que "come" os cliques,
    ; sem barra de tarefas e sem receber foco (WS_EX_NOACTIVATE)
    Overlay := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x08000000")
    Overlay.BackColor := "000000"
    Overlay.Show("NA x" Painel.L " y" Painel.T " w" (Painel.R - Painel.L) " h" (Painel.B - Painel.T))
    WinSetTransparent 1, Overlay.Hwnd
}

RemoverOverlay() {
    global Overlay
    if Overlay {
        Overlay.Destroy()
        Overlay := 0
    }
}

PrenderCursor() {
    if !Usuario
        return
    rc := Buffer(16)
    NumPut "Int", Usuario.L, "Int", Usuario.T, "Int", Usuario.R, "Int", Usuario.B, rc
    DllCall("ClipCursor", "Ptr", rc)
}

SoltarCursor() => DllCall("ClipCursor", "Ptr", 0)

; ---------------------------------------------------------------------
;  MONITORES
; ---------------------------------------------------------------------
DetectarMonitores() {
    global Painel, Usuario
    n := MonitorGetCount()
    prim := MonitorGetPrimary()
    alvo := 0
    cfgMon := Trim(Cfg.MonitorPainel)
    if IsInteger(cfgMon) {
        alvo := Integer(cfgMon)
    } else if (cfgMon != "") {
        ; nome do monitor, ex.: DISPLAY2 ou \\.\DISPLAY2 (nao muda quando a ordem muda)
        Loop n {
            nome := MonitorGetName(A_Index)
            if (nome = cfgMon || nome = "\\.\" cfgMon) {
                alvo := A_Index
                break
            }
        }
        if !alvo
            Log("Monitor '" cfgMon "' do config.ini nao encontrado")
    }
    if (alvo = 0 && (cfgMon = "" || cfgMon = "0")) {
        Loop n {
            if (A_Index != prim) {
                alvo := A_Index
                break
            }
        }
    }
    if (n < 2 || alvo < 1 || alvo > n) {
        Painel := 0
        MonitorGet prim, &l, &t, &r, &b
        Usuario := {L: l, T: t, R: r, B: b}
        return false
    }
    MonitorGet alvo, &l, &t, &r, &b
    Painel := {L: l, T: t, R: r, B: b}
    outro := (alvo = prim) ? (alvo = 1 ? 2 : 1) : prim
    MonitorGet outro, &l, &t, &r, &b
    Usuario := {L: l, T: t, R: r, B: b}
    return true
}

MudouTela(*) {
    SetTimer ReaplicarTela, -2000
}

ReaplicarTela() {
    estava := Bloqueado
    tem := DetectarMonitores()
    Log("Mudanca de monitores detectada (2a tela " (tem ? "presente" : "ausente") ")")
    if estava {
        RemoverOverlay()
        if tem
            Bloquear()
        else
            SoltarCursor()
    }
}

; ---------------------------------------------------------------------
;  TURNOS E VIGILANCIA
; ---------------------------------------------------------------------
TurnoAtual() {
    h := Integer(A_Hour)
    return (h >= Cfg.InicioDia && h < Cfg.FimDia) ? "Dia" : "Noite"
}

ChecarVirada() {
    ; trava ficou desativada por falta da senha do TI e ela foi cadastrada depois
    if (!Bloqueado && !FimDesbloqueio && !EmLogin && Painel && LerCredencial(Cfg.CredTI))
        Bloquear()
    if EmLogin || !Bloqueado || !Painel   ; nao mexe enquanto o TI esta trabalhando
        return
    salvo := IniRead(STATE_FILE, "Estado", "Turno", "")
    if (salvo = TurnoAtual())
        return
    if (salvo != "" && !Cfg.TrocarNaVirada)
        return
    if (A_TickCount - UltimaTentativa < 5 * 60000)   ; se falhou, tenta de novo a cada 5 min
        return
    Log(salvo = "" ? "Login pendente, tentando de novo" : "Virada de turno: " salvo " -> " TurnoAtual())
    RotinaLogin()
}

ChecarNexusAberto() {
    global NexusHwnd
    if EmLogin || !Bloqueado || !Painel
        return
    AtualizarPidsNexus()
    if !(NexusHwnd && WinExist(NexusHwnd))
        NexusHwnd := AcharJanelaNexus()
    if NexusHwnd {
        try {
            if (WinGetMinMax(NexusHwnd) = -1) {      ; minimizado: restaura sem foco
                DllCall("ShowWindow", "Ptr", NexusHwnd, "Int", 4)
                Log("Nexus estava minimizado, restaurado")
                return
            }
        }
        ; Nexus saiu da 2a tela por algum motivo: recoloca (sem dar foco)
        if !NaTelaDoPainel(NexusHwnd) {
            Log("Nexus estava fora da 2a tela, recolocando")
            try WinMove Painel.L, Painel.T, Painel.R - Painel.L, Painel.B - Painel.T, NexusHwnd
        }
        return
    }
    ; espera de 5 min so se o ultimo login FALHOU (evita ficar tentando com senha errada);
    ; se so fecharam a janela, reabre na hora
    ultimoOk := IniRead(STATE_FILE, "Estado", "Turno", "") != ""
    if (!ultimoOk && A_TickCount - UltimaTentativa < 5 * 60000)
        return
    Log("Nexus foi fechado, reabrindo")
    RotinaLogin()
}

; ---------------------------------------------------------------------
;  ATALHOS DO TI
; ---------------------------------------------------------------------
^!+F12::PedirDesbloqueio()

#HotIf !Bloqueado && !EmLogin
^!+F11::BloquearAgora()
^!+F10::RefazerLogin()
^!+F9::Encerrar()
#HotIf Bloqueado
#p::return            ; Win+P (trocar modo de projecao) bloqueado
#HotIf

PedirDesbloqueio() {
    global FimDesbloqueio
    if !Bloqueado || EmLogin
        return
    cred := LerCredencial(Cfg.CredTI)
    if !cred {
        Log("Credencial do TI '" Cfg.CredTI "' nao cadastrada, desbloqueio impossivel")
        Aviso("Senha do TI nao cadastrada")
        return
    }
    x := Usuario.L + (Usuario.R - Usuario.L) // 2 - 150
    y := Usuario.T + (Usuario.B - Usuario.T) // 2 - 70
    r := InputBox("Senha do TI:", "Painel Nexus", "Password* w300 h120 x" x " y" y)
    if (r.Result != "OK")
        return
    if (r.Value == cred.Senha) {
        Destravar_Interno()
        FimDesbloqueio := A_TickCount + Cfg.MinutosDesbloqueio * 60000
        Log("Destravado pelo TI por " Cfg.MinutosDesbloqueio " min")
        Aviso("2a tela destravada por " Cfg.MinutosDesbloqueio " min")
    } else {
        Log("Tentativa de desbloqueio com senha errada")
        Sleep 3000
    }
}

BloquearAgora() {
    global FimDesbloqueio := 0
    Bloquear()
    Aviso("2a tela travada")
}

RefazerLogin() {
    global FimDesbloqueio := 0
    Log("TI pediu para refazer o login")
    RotinaLogin()
}

Encerrar() {
    Log("Script encerrado pelo TI")
    SoltarCursor()
    ExitApp
}

; ---------------------------------------------------------------------
;  UTILITARIOS
; ---------------------------------------------------------------------
LerCredencial(alvo) {
    pCred := 0
    if !DllCall("Advapi32\CredReadW", "Str", alvo, "UInt", 1, "UInt", 0, "Ptr*", &pCred)
        return ""
    tamanho := NumGet(pCred, 32, "UInt")
    pBlob   := NumGet(pCred, 40, "Ptr")
    pUser   := NumGet(pCred, 72, "Ptr")
    senha   := (tamanho && pBlob) ? StrGet(pBlob, tamanho // 2, "UTF-16") : ""
    usuario := pUser ? StrGet(pUser, "UTF-16") : ""
    DllCall("Advapi32\CredFree", "Ptr", pCred)
    return {Usuario: usuario, Senha: senha}
}

; Identifica a entrada atual no Windows pela hora em que o explorer.exe
; do usuario comecou (muda a cada logon/reinicio)
MarcaDaSessao() {
    marca := ""
    sid := 0
    DllCall("ProcessIdToSessionId", "UInt", ProcessExist(), "UInt*", &sid)
    try {
        for p in ComObjGet("winmgmts:").ExecQuery("SELECT CreationDate FROM Win32_Process WHERE Name='explorer.exe' AND SessionId=" sid) {
            if (marca = "" || StrCompare(p.CreationDate, marca) < 0)
                marca := p.CreationDate
        }
    }
    return marca != "" ? marca : FormatTime(, "yyyyMMdd")
}

ClicarNoPainel(x, y) {
    Click Painel.L + x, Painel.T + y
}

GarantirAtivo(hwnd) {
    try {
        WinActivate hwnd
        return WinWaitActive(hwnd, , 2)
    }
    return 0
}

VoltarMouseParaUsuario() {
    if Usuario
        MouseMove Usuario.L + (Usuario.R - Usuario.L) // 2, Usuario.T + (Usuario.B - Usuario.T) // 2, 0
}

Aviso(msg) {
    ToolTip msg, Usuario.L + 40, Usuario.T + 40
    SetTimer () => ToolTip(), -3000
}

Log(msg) {
    try FileAppend FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " msg "`n", LOG_FILE, "UTF-8"
}

LerConfig() {
    c := {}
    c.Url  := IniRead(CFG_FILE, "Nexus", "Url", "")
    c.EdgeExe := IniRead(CFG_FILE, "Nexus", "EdgeExe", "")
    if (c.EdgeExe = "") {
        for caminho in [EnvGet("ProgramFiles(x86)") "\Microsoft\Edge\Application\msedge.exe"
                      , EnvGet("ProgramFiles") "\Microsoft\Edge\Application\msedge.exe"]
            if FileExist(caminho) {
                c.EdgeExe := caminho
                break
            }
    }
    c.UrlPainel       := IniRead(CFG_FILE, "Nexus", "UrlPainel", "")
    c.EsperaAposLogin := Integer(IniRead(CFG_FILE, "Nexus", "SegundosAposLogin", "1"))
    c.Perfil := IniRead(CFG_FILE, "Nexus", "PastaPerfil", "")
    if (c.Perfil = "")
        c.Perfil := STATE_DIR "\perfil-edge"

    c.AbrirTrabalho  := IniRead(CFG_FILE, "TelaTrabalho", "Abrir", "1") = "1"
    c.UrlTrabalho    := IniRead(CFG_FILE, "TelaTrabalho", "Url", "")
    c.PerfilTrabalho := STATE_DIR "\perfil-trabalho-chrome"
    c.ModoAppTrabalho := IniRead(CFG_FILE, "TelaTrabalho", "ModoApp", "0") = "1"
    c.ChromeExe := IniRead(CFG_FILE, "TelaTrabalho", "ChromeExe", "")
    if (c.ChromeExe = "") {
        for caminho in [EnvGet("ProgramFiles") "\Google\Chrome\Application\chrome.exe"
                      , EnvGet("ProgramFiles(x86)") "\Google\Chrome\Application\chrome.exe"
                      , EnvGet("LOCALAPPDATA") "\Google\Chrome\Application\chrome.exe"]
            if FileExist(caminho) {
                c.ChromeExe := caminho
                break
            }
    }

    c.InicioDia      := Integer(IniRead(CFG_FILE, "Turnos", "InicioDia", "7"))
    c.FimDia         := Integer(IniRead(CFG_FILE, "Turnos", "FimDia", "19"))
    c.CredDia        := IniRead(CFG_FILE, "Turnos", "CredencialDia", "Nexus_Dia")
    c.CredNoite      := IniRead(CFG_FILE, "Turnos", "CredencialNoite", "Nexus_Noite")
    c.TrocarNaVirada := IniRead(CFG_FILE, "Turnos", "TrocarLoginNaVirada", "1") = "1"

    c.ModoLogin              := IniRead(CFG_FILE, "Login", "Modo", "navegador")
    c.PortaDebug             := Integer(IniRead(CFG_FILE, "Login", "PortaDebug", "9339"))
    c.EsperaPagina           := Integer(IniRead(CFG_FILE, "Login", "SegundosEsperaPagina", "20"))
    c.TituloPronto           := IniRead(CFG_FILE, "Login", "TituloPaginaCarregada", "NEXUS")
    c.FolgaAposCarregar      := Round(Float(IniRead(CFG_FILE, "Login", "SegundosFolgaAposCarregar", "3")) * 1000)
    c.ClicarUsuarioX         := Integer(IniRead(CFG_FILE, "Login", "ClicarUsuarioX", "0"))
    c.ClicarUsuarioY         := Integer(IniRead(CFG_FILE, "Login", "ClicarUsuarioY", "0"))
    c.TabsAteUsuario         := Integer(IniRead(CFG_FILE, "Login", "TabsAteUsuario", "0"))
    c.TabsEntreUsuarioESenha := Integer(IniRead(CFG_FILE, "Login", "TabsEntreUsuarioESenha", "1"))

    c.MonitorPainel := IniRead(CFG_FILE, "Tela", "MonitorPainel", "0")

    c.CredTI             := IniRead(CFG_FILE, "TI", "CredencialTI", "Nexus_TI")
    c.MinutosDesbloqueio := Integer(IniRead(CFG_FILE, "TI", "MinutosDesbloqueio", "15"))
    return c
}
