# Faz o login do Nexus por dentro do Edge do painel (porta de depuracao local 127.0.0.1)
# e vai para o modo TV na mesma janela. Chamado pelo NexusPainel.ahk.
# Usuario e senha chegam pelas variaveis de ambiente NEXUS_USER / NEXUS_PASS
# (nao aparecem na linha de comando nem no log).
#
# Codigos de saida:
#   0  = logado e na tela do painel
#   10 = login recusado / nao entrou
#   11 = logou, mas a tela do painel nao confirmou
#   outros = nao deu para usar a porta (o .ahk volta para o metodo de digitar)

param(
    [int]$Porta = 9339,
    [string]$UrlPainel = '',
    [string]$Log = ''
)

$ErrorActionPreference = 'Stop'

function Log($m) {
    if ($Log) {
        try { Add-Content -Path $Log -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + "  [login] " + $m) -Encoding UTF8 } catch {}
    }
}

$user = $env:NEXUS_USER
$pass = $env:NEXUS_PASS
if (-not $user -or -not $pass) { Log 'usuario/senha nao recebidos'; exit 2 }

# ---- 1. acha a aba do Nexus na porta de depuracao
$wc = New-Object System.Net.WebClient
$wc.Proxy = $null
$wsUrl = $null
$fim = (Get-Date).AddSeconds(30)
while (-not $wsUrl) {
    try {
        $alvos = $wc.DownloadString("http://127.0.0.1:$Porta/json/list") | ConvertFrom-Json
        $pg = $alvos | Where-Object { $_.type -eq 'page' -and $_.url -like 'http*' } | Select-Object -First 1
        if ($pg) { $wsUrl = $pg.webSocketDebuggerUrl }
    } catch {}
    if ($wsUrl) { break }
    if ((Get-Date) -gt $fim) { Log "Edge nao respondeu na porta $Porta"; exit 3 }
    Start-Sleep -Milliseconds 300
}

# ---- 2. conecta
$ct = [Threading.CancellationToken]::None
$sock = New-Object System.Net.WebSockets.ClientWebSocket
try {
    $sock.ConnectAsync([Uri]$wsUrl, $ct).Wait(10000) | Out-Null
} catch {}
if ($sock.State -ne 'Open') { Log 'nao conectou no Edge'; exit 5 }

$script:id = 0
$buf = New-Object byte[] 65536

function Cdp($metodo, $params) {
    $script:id++
    $msg = @{ id = $script:id; method = $metodo; params = $params } | ConvertTo-Json -Depth 10 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($msg)
    $sock.SendAsync((New-Object 'ArraySegment[byte]' (,$bytes)), 'Text', $true, $ct).Wait() | Out-Null
    while ($true) {
        $ms = New-Object IO.MemoryStream
        do {
            $t = $sock.ReceiveAsync((New-Object 'ArraySegment[byte]' (,$buf)), $ct)
            if (-not $t.Wait(15000)) { throw 'sem resposta do Edge' }
            $r = $t.Result
            $ms.Write($buf, 0, $r.Count)
        } while (-not $r.EndOfMessage)
        $resp = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
        if ($resp.id -eq $script:id) { return $resp }
    }
}

# roda JavaScript na pagina e devolve o valor (ou $null se a pagina estiver trocando)
function Js($expr) {
    try {
        $r = Cdp 'Runtime.evaluate' @{ expression = $expr; returnByValue = $true }
        return $r.result.result.value
    } catch { return $null }
}

function Esperar($expr, $seg) {
    $fim = (Get-Date).AddSeconds($seg)
    while ((Get-Date) -lt $fim) {
        if (Js $expr) { return $true }
        Start-Sleep -Milliseconds 300
    }
    return $false
}

# ---- 3. login (ate 2 tentativas)
$U = ConvertTo-Json $user
$P = ConvertTo-Json $pass
$preenche = @"
(function(u,p){
  var d=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value');
  function s(el,v){ el.focus(); d.set.call(el,v);
    el.dispatchEvent(new Event('input',{bubbles:true}));
    el.dispatchEvent(new Event('change',{bubbles:true})); }
  s(document.querySelector('#email'),u);
  s(document.querySelector('#password'),p);
  var b=document.querySelector('form button[type=submit]')||document.querySelector('button[type=submit]');
  b.click(); return true;
})($U,$P)
"@

$ok = $false
for ($t = 1; $t -le 2 -and -not $ok; $t++) {
    if (Js "location.pathname.indexOf('/dashboard')===0") { $ok = $true; break }
    if (-not (Esperar "!!document.querySelector('#email') && !!document.querySelector('#password')" 20)) {
        Log "formulario de login nao apareceu (tentativa $t)"
        Js "location.href='/'" | Out-Null
        Start-Sleep -Seconds 2
        continue
    }
    Js $preenche | Out-Null
    if (Esperar "location.pathname.indexOf('/dashboard')===0" 15) { $ok = $true; break }
    $erro = Js "(document.body.innerText.match(/credenciais[^\n]*|inv[aá]lid[^\n]*/i)||[''])[0]"
    Log "login nao entrou (tentativa $t) $erro"
    Js "location.href='/'" | Out-Null
    Start-Sleep -Seconds 2
}
if (-not $ok) { $sock.Dispose(); exit 10 }
Log 'login OK'

# ---- 4. vai para a tela do painel na mesma janela
if ($UrlPainel) {
    $Url = ConvertTo-Json $UrlPainel
    Js "location.href=$Url" | Out-Null
    Start-Sleep -Milliseconds 800
    $pronto = "document.readyState==='complete' && location.href.indexOf($Url)===0 && document.body.innerText.length>60 && document.body.innerText.indexOf('Fazer Login')<0"
    if (-not (Esperar $pronto 20)) {
        Log 'tela do painel nao confirmou (pode ter ficado em Fazer Login)'
        $sock.Dispose(); exit 11
    }
    Log "tela do painel aberta: $UrlPainel"
}
$sock.Dispose()
exit 0
