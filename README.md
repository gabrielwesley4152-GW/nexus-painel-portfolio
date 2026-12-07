# Painel Nexus: login automático por turno e trava da 2ª tela

Automação em **AutoHotkey v2 + PowerShell** para PCs de chão de fábrica com duas telas: a TV mostra o painel de produção (Nexus OEE) **sempre logado com o usuário do turno**, e ninguém consegue mexer nela. A outra tela continua livre para o operador trabalhar.

> Este projeto foi desenvolvido para uso real em uma indústria. Nesta versão pública, os endereços internos foram trocados por exemplos. Senhas nunca ficam em arquivo: ficam no Gerenciador de Credenciais do Windows.

![Diagrama: PC com duas telas, login por turno e TV travada](docs/diagrama.svg)

## O problema

O painel de produção na TV vivia deslogado, logado com o usuário errado ou com alguém clicando nele. O login muda por turno (dia/noite), e toda vez a TI precisava ir até a máquina.

## O que faz

- **Abre o painel sozinho** ao entrar no Windows, no Edge com perfil isolado, em tela cheia na 2ª tela, e espera a TV ligar se ela ligar depois do PC.
- **Login por turno**: 07h–19h usa a credencial do dia e 19h–07h a da noite. **Troca sozinho na virada**, sem reiniciar.
- **Trava a 2ª tela**: o mouse fica preso na 1ª tela, uma camada invisível bloqueia cliques, o painel nunca recebe foco (nem por Alt+Tab), janelas arrastadas com Win+Shift+seta voltam e Win+P fica bloqueado.
- **Autocorreção**: reabre e refaz o login se o painel for fechado, e a tarefa agendada ressuscita o script em até 5 min se alguém matá-lo.
- **Atalhos da TI**: Ctrl+Alt+Shift+F12 pede a senha da TI e destrava por 15 min. Há também atalhos para travar na hora, refazer o login ou encerrar.
- **Tela de trabalho**: opcionalmente abre o mesmo sistema no Chrome na tela do operador, sem login automático.

## Decisões técnicas

- **Login pelo DevTools Protocol, não por teclado**: o modo padrão (`login-nexus.ps1`) conecta no Edge por uma porta de depuração **só em 127.0.0.1**, preenche o formulário por dentro da página e **confirma que o login entrou**. O modo antigo, que "digita" com Tab, fica só como plano B e confere o foco antes de cada campo, para nunca digitar a senha em outra janela.
- **Credenciais no Gerenciador do Windows** (`cadastrar-senhas.ps1` com `cmdkey`): nada de senha em `.ini` ou no script.
- **Instalação endurecida**: `instalar.ps1` copia para `C:\NexusPainel` com permissão **somente leitura** para usuários comuns e cria a tarefa agendada. O usuário do painel não é administrador.
- **Tudo configurável** em `config.ini` (URLs, horários dos turnos, monitor do painel, tempos de espera), sem mexer no código.

## Arquivos

| Arquivo | Função |
|---|---|
| `NexusPainel.ahk` | Script principal: abre, loga, trava a tela, atalhos da TI |
| `login-nexus.ps1` | Login pelo protocolo de depuração do Edge |
| `config.ini` | Configuração |
| `cadastrar-senhas.ps1` | Grava as credenciais dos turnos e da TI no Windows |
| `instalar.ps1` / `atualizar.ps1` / `desinstalar.ps1` | Instala, atualiza e remove a tarefa agendada |
| `identificar-monitores.ahk` | Mostra o nome de cada monitor para configurar o painel |

O passo a passo de instalação, as recomendações para o PC e as limitações conhecidas estão no [LEIA-ME.md](LEIA-ME.md).

---

Quer um sistema parecido para a sua empresa? Fale comigo pelo **[WhatsApp (82) 99602-1569](https://wa.me/5582996021569)** ou por **[e-mail](mailto:gabrielwesley4152@gmail.com)**: me conte o problema e eu digo como resolveria.

Desenvolvido por **Gabriel Wesley**: sistemas sob medida, automação e monitoramento. Veja outros projetos no [meu perfil](https://github.com/gabrielwesley4152-GW).
