# Pauta

Ajuda ao vivo nas suas chamadas, no macOS. A Pauta flutua por cima da chamada, legenda o que as pessoas falam, traduz e sugere uma resposta quando alguém faz uma pergunta.

[Site](https://pademacena.github.io/pauta-live/pt/) · [English](README.md)

![A Pauta sugerindo uma resposta em inglês, com a tradução em português](docs/img/answer-pt.png)

## O que ela faz

- **Legenda e tradução.** Ouve inglês, espanhol, francês ou português e mostra a tradução em português ou inglês.
- **Responde sem clique.** Depois de uma pausa, decide se alguém precisa de resposta. Dá para desligar.
- **Explica, responde às suas perguntas e resume** a conversa.
- **Usa suas notas** (.md ou .txt) e, com o Claude Code, **seus plugins e conectores**, só para leitura.

## Requisitos

- macOS 26 ou mais novo, em Apple Silicon
- Command Line Tools: `xcode-select --install` (não precisa do Xcode)
- Uma conta para responder:

| Opção | O que precisa |
| --- | --- |
| Ollama | Ollama aberto com um modelo |
| Claude API | Uma chave de API da Anthropic |
| OpenAI API | Uma chave de API da OpenAI |
| Outra API | Um endereço compatível com a API da OpenAI |
| Comando do Terminal | `claude` (Claude Code) ou `codex`, já com login, ou um alias, função ou script seu para eles |

Nos comandos do Terminal, a Pauta roda o programa oficial no seu Mac e nunca lê as credenciais dele. Confira se os termos do seu plano permitem esse uso. Uma chave de API ou um modelo local evita a dúvida.

## Instalar

    git clone https://github.com/pademacena/pauta-live.git
    cd pauta-live
    ./app/build.sh
    open app/build/Pauta.app

A assinatura é local, para uso no seu próprio Mac. O app não é notarizado; não redistribua o app compilado.

## Privacidade

- Áudio, transcrição e tradução ficam no seu Mac. O áudio nunca é gravado em disco.
- O texto da conversa e as notas que você selecionou vão para a conta escolhida quando a Pauta responde, explica, pesquisa ou resume. Com a resposta automática ligada, isso acontece depois das pausas da conversa.
- As chaves de API ficam nas Chaves do macOS e só são enviadas ao endereço que você definiu. `http` sem criptografia só é aceito neste Mac ou, sem chave, na rede local.
- Conversas e notas marcadas como de trabalho só vão para contas marcadas como "Pode receber empresa".
- A pesquisa nos plugins não usa o terminal nem escreve nada, e bloqueia os arquivos de segredo mais comuns; para bloquear outros, rode `defaults write com.opaulodev.pauta bloquear "privado/**,*.kdbx"`. Isso reduz o risco, mas não elimina: ligue só plugins em que você confia.
- `~/Library/Logs/Pauta.log` registra etapas e número de palavras, nunca o que foi dito.

**Avise as pessoas antes de transcrever uma conversa.** Muitos lugares exigem consentimento. Siga a lei do lugar e as regras da sua empresa.

## Atalhos

| Teclas | Ação |
| --- | --- |
| ⌃⌥R | Sugerir uma resposta |
| ⌃⌥E | Explicar o que estão dizendo |
| ⌃⌥P | Mostrar ou esconder a Pauta |

## Limites conhecidos

- Termos técnicos em inglês falados no meio do português costumam ser transcritos errado.
- Com o microfone ligado e sem fone, a voz dos outros é ouvida duas vezes.
- As janelas aparecem quando você compartilha a tela inteira, a não ser que você ligue "Ocultar a Pauta ao compartilhar a tela". Depende do macOS e do app de chamada, então teste antes. O ícone na barra de menus continua visível.
- Os plugins só funcionam com comandos do Claude Code.
- Modelos locais com pouca memória de contexto podem cortar resumos longos.

O modo de desenvolvimento e de teste está no [README em inglês](README.md#development).

## Licença

[Apache 2.0](LICENSE). Sem vínculo com Anthropic, OpenAI ou Ollama.
