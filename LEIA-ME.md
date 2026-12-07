# Painel Nexus: login automático e trava da 2ª tela

## O que faz

Ao entrar no Windows (30 s depois), o script:

1. Espera a 2ª tela aparecer, caso a TV ligue depois do PC.
2. Abre o Nexus no **Edge** com um perfil próprio, separado do navegador do dia a dia, na 2ª tela e em tela cheia.
3. Faz login com o usuário do turno: **07:00–18:59 = Dia**, **19:00–06:59 = Noite**.
4. Roda os passos extras (função `PassosExtras` no `.ahk`).
5. **Trava a 2ª tela**:
   - O mouse fica preso na 1ª tela.
   - Uma camada invisível cobre a 2ª tela e bloqueia cliques.
   - O Nexus nunca recebe o foco, então o teclado não chega nele (nem por Alt+Tab).
   - Janela arrastada para lá com Win+Shift+seta volta para a 1ª tela.
   - Win+P fica bloqueado.

Enquanto está rodando, o script também:

- Troca o login sozinho às 07:00 e às 19:00.
- Reabre e refaz o login se o Nexus for fechado.
- Volta em até 5 min se alguém matar o script. Nesse caso não refaz o login se o Nexus continuar aberto.

## Atalhos do TI

| Atalho | Ação |
|---|---|
| **Ctrl+Alt+Shift+F12** | Pede a senha do TI e destrava por 15 min (ajustável). Depois trava sozinho. |
| Ctrl+Alt+Shift+F11 | Trava na hora |
| Ctrl+Alt+Shift+F10 | Refaz o login agora |
| Ctrl+Alt+Shift+F9 | Encerra o script |

Os três últimos só funcionam com a tela destravada.

O log fica em `%LOCALAPPDATA%\NexusPainel\nexus-painel.log`.

## Instalação (no PC do painel)

### 1. Instalar o AutoHotkey v2

1. Acesse https://www.autohotkey.com e clique em **Download → Download v2.0**.
2. Rode o instalador e escolha **Install** (padrão, para todos os usuários).
3. Confira se existe o arquivo `C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe`.

### 2. Copiar a pasta `nexus-painel` para o PC do painel

### 3. Instalar a tarefa (PowerShell **como administrador**)

```powershell
cd <pasta nexus-painel>
powershell -ExecutionPolicy Bypass -File .\instalar.ps1 -Usuario NOME_DO_USUARIO_DO_PAINEL
```

O script copia os arquivos para `C:\NexusPainel`, que fica somente leitura para usuários comuns, e cria a tarefa **Nexus Painel**.

### 4. Cadastrar as senhas

Faça isso logado como o **usuário do painel**, num PowerShell normal (não administrador):

```powershell
powershell -ExecutionPolicy Bypass -File C:\caminho\nexus-painel\cadastrar-senhas.ps1
```

São cadastradas três credenciais:

- `Nexus_Dia`: usuário e senha do turno do dia.
- `Nexus_Noite`: usuário e senha do turno da noite.
- `Nexus_TI`: senha para destravar.

### 5. Editar `C:\NexusPainel\config.ini`

- Em `Url=`, coloque o endereço do Nexus.
- Se o campo de usuário **não** vem selecionado ao abrir a página, preencha `ClicarUsuarioX/Y` ou `TabsAteUsuario`.

### 5b. Conferir os monitores

A tela de quem trabalha precisa ser a **principal** do Windows (Configurações → Sistema → Tela). Se não puder ser, dê dois cliques em `identificar-monitores.ahk`, veja o nome que aparece na TV do painel (ex.: `DISPLAY2`) e coloque esse nome em `MonitorPainel=`.

### 6. Testar

1. Faça logoff e logon (ou rode a tarefa no Agendador).
2. Acompanhe o log.

### 7. Passos extras depois do login

Edite a função `PassosExtras` em `C:\NexusPainel\NexusPainel.ahk`. Há exemplos comentados lá dentro.

## Recomendações para o PC do painel

- **Logon automático no Windows**: sem ele, nada roda até alguém digitar a senha. Use o *Autologon* da Sysinternals (Microsoft).
- **Desativar bloqueio de tela, proteção de tela e suspensão.** O bloqueio do Windows cobre as duas telas e a sessão do Nexus pode cair.
- **O usuário do painel não deve ser administrador.** Assim ninguém altera o script nem a tarefa.

## Limitações

- O script não sabe se o Nexus derrubou a sessão sozinho (timeout do sistema). Se isso acontecer, use Ctrl+Alt+Shift+F12 e depois F10.
- O login é feito "digitando" usuário e senha. Antes de cada campo, o script confere se o Nexus está em foco, para nunca digitar a senha em outra janela. Se alguém estiver mexendo no PC bem na hora, o login falha e é refeito em 5 min.
- Quem tem acesso ao usuário do Windows do painel consegue, com conhecimento técnico, ler as credenciais do Gerenciador de Credenciais. Por isso o usuário não deve ser administrador e só o TI deve saber a senha dele.
