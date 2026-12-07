; Mostra em cada monitor o nome dele (por 10 segundos).
; Use o nome que aparecer na tela do painel em MonitorPainel= no config.ini.
#Requires AutoHotkey v2.0
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
prim := MonitorGetPrimary()
Loop MonitorGetCount() {
    MonitorGet A_Index, &l, &t, &r, &b
    nome := StrReplace(MonitorGetName(A_Index), "\\.\")
    g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale")
    g.BackColor := "1E3A8A"
    g.SetFont("s48 bold cFFFFFF", "Segoe UI")
    g.AddText("Center w600", nome)
    g.SetFont("s16 norm cFFFFFF")
    g.AddText("Center w600", (A_Index = prim ? "PRINCIPAL do Windows" : "secundario") "`n" (r - l) "x" (b - t))
    g.Show("NA x" (l + (r - l) // 2 - 320) " y" (t + (b - t) // 2 - 120) " w640 h240")
}
Sleep 10000
ExitApp
