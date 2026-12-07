# Cadastra no Gerenciador de Credenciais do Windows as senhas usadas pelo painel.
# IMPORTANTE: rode logado com o MESMO usuario do Windows que fica no PC do painel
# (as credenciais sao por usuario). Nao precisa ser como administrador.

$itens = @(
    @{ Nome = 'Nexus_Dia';   Descricao = 'Login do Nexus das 07h as 19h';            PedeUsuario = $true  },
    @{ Nome = 'Nexus_Noite'; Descricao = 'Login do Nexus das 19h as 07h';            PedeUsuario = $true  },
    @{ Nome = 'Nexus_TI';    Descricao = 'Senha do TI para destravar a 2a tela';     PedeUsuario = $false }
)

foreach ($i in $itens) {
    Write-Host ""
    Write-Host "== $($i.Descricao) ($($i.Nome)) ==" -ForegroundColor Cyan
    $resp = Read-Host "Cadastrar/alterar? (S/N)"
    if ($resp -notmatch '^[sS]') { continue }

    $usuario = if ($i.PedeUsuario) { Read-Host "E-mail de login do Nexus (ex.: fulano@empresa.com.br)" } else { 'TI' }
    if ($i.PedeUsuario -and $usuario -notmatch '@') {
        Write-Host 'O Nexus so aceita e-mail no login. Tente de novo.' -ForegroundColor Red
        continue
    }
    $seg     = Read-Host "Senha" -AsSecureString
    $senha   = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
                 [Runtime.InteropServices.Marshal]::SecureStringToBSTR($seg))

    if ($senha -match '"') {
        Write-Host 'A senha tem aspas ("), que o cmdkey nao aceita. Use outra senha.' -ForegroundColor Red
        continue
    }

    cmdkey /generic:$($i.Nome) /user:$usuario /pass:$senha | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "OK, salvo." -ForegroundColor Green
    } else {
        Write-Host "Falhou (codigo $LASTEXITCODE)." -ForegroundColor Red
    }
    $senha = $null
}

Write-Host ""
Write-Host "Conferir: cmdkey /list:Nexus*"
cmdkey /list:Nexus*
