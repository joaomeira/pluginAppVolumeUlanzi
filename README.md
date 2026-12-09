# Volume do App para Ulanzi Studio

[![Available on Ulanzi Community Store](https://raw.githubusercontent.com/narlei/ulanzicommunitystore/main/docs/badges/ulanzi-community-store.svg)](https://ulanzicommunitystore.narlei.com)

Plugin para o **Ulanzi Studio** (Ulanzi Deck D200 e compatíveis) que muda o volume **só do programa que está na frente**, pelo dial ou por botões — e mostra **qual programa** está mudando e **quanto** está o volume, no botão e num popup na tela.

## Ações

- **Volume do app (dial)**: gire para mudar o volume, aperte para ligar/desligar o mudo. Girando com o dial apertado, o passo é 3x maior.
- **Aumentar / Diminuir volume do app** (botões): segurando, continua mudando.
- **Mudo do app** (botão).

O botão mostra sempre o ícone, o nome e o volume do programa em foco.

## Popup na tela

Opcional. Mostra o nome do programa e uma barra com o volume quando ele muda.

- Mostrar só o nome, só a barra ou os dois.
- Posição: embaixo, em cima, no meio ou nos cantos da direita.
- Duração e tamanho ajustáveis, com botão "Testar popup".
- Não rouba o foco nem bloqueia o clique.

## Outras opções

- Passo de cada clique do dial / toque no botão.
- Quando o programa em foco não tem som: mudar o volume geral, mudar o último programa com som ou não fazer nada.
- Navegadores (que tocam o som em outro processo) e apps da Microsoft Store funcionam.

## Instalação

Instale pela [Ulanzi Community Store](https://ulanzicommunitystore.narlei.com) ou baixe o `br.com.meyrx.ulanzi.appvolume.ulanziPlugin.zip` da [última versão](https://github.com/joaomeira/pluginAppVolumeUlanzi/releases/latest), extraia em `%APPDATA%\Ulanzi\UlanziDeck\Plugins\` e reinicie o Ulanzi Studio (feche pela bandeja). Só Windows.

## Desenvolvimento

- `node dev/mock.mjs` — testa sem o Ulanzi real (usa um processo de teste tocando silêncio).
- `node dev/store-images.mjs` — gera as imagens da loja em `resources/`.
- `powershell -ExecutionPolicy Bypass -File dev\deploy.ps1` — instala a versão do repositório no Ulanzi Studio.

## Licença

MIT. As pastas `libs` e `plugin/ulanzi-api` são do [SDK da Ulanzi](https://github.com/UlanziTechnology/UlanziDeckPlugin-SDK) e seguem a licença Apache 2.0 delas.
