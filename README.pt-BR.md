# Prancheta

[English](README.md) · **Português**

[![CI](https://github.com/victorarthae/Prancheta/actions/workflows/ci.yml/badge.svg)](https://github.com/victorarthae/Prancheta/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/victorarthae/Prancheta)](https://github.com/victorarthae/Prancheta/releases/latest)
[![Build provenance](https://img.shields.io/badge/build-provenance%20attested-2ea44f)](https://github.com/victorarthae/Prancheta/attestations)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
[![Licença: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

![Prancheta: histórico da área de transferência para macOS, feito para não vazar segredos](docs/images/hero.pt-BR.png)

Histórico da área de transferência para macOS, no estilo do Windows + V. Fica
na barra de menus, guarda tudo que você copia (texto, texto formatado, links,
imagens e arquivos) e, com um atalho, abre um painel para escolher o que volta
para a área de transferência e já colar onde o cursor está.

O diferencial: **ele reconhece senhas, tokens e chaves e nunca grava esses
itens em disco.** Eles ficam só na memória, mascarados, e expiram sozinhos.

<p align="center">
  <img src="docs/images/panel-light.pt-BR.png" width="400" alt="Painel do Prancheta no modo claro, com um token do GitHub e uma URL de banco mascarados como só na memória">
  <img src="docs/images/panel-dark.pt-BR.png" width="400" alt="Painel do Prancheta no modo escuro">
</p>

## Como usar

| Tecla | O que faz |
| --- | --- |
| ⇧⌘V | Abre/fecha o histórico (trocável no menu da barra) |
| ↑ ↓, PgUp, PgDn | Navega na lista |
| ↩ ou clique | Coloca o item na área de transferência e cola no app em uso |
| ⇧↩ | Cola como texto puro (sem formatação; em arquivos, cola os caminhos entre aspas) |
| ⌘1 a ⌘9 | Cola direto o item da posição |
| ⌘P | Fixa/desafixa o item (fixados não saem com "Limpar histórico" nem pelo limite) |
| ⌘⌫ | Apaga o item (fixado precisa ser desafixado antes; com texto na busca, apaga a busca) |
| ⇥ | Alterna entre Todos e Fixados |
| digitar | Busca no histórico (ignora maiúsculas e acentos) |
| esc | Limpa a busca; com a busca vazia, fecha |

A escolha pelo teclado vale ao soltar a tecla, e teclas e cliques nos
primeiros 0.3s depois de abrir o painel são ignorados, para um ↩ que já vinha
sendo digitado não escolher um item sozinho. O atalho e o ⌘V seguem o layout
de teclado em uso (em Dvorak, por exemplo, a tecla física do V é outra).

A interface está em português e em inglês, conforme o idioma do Mac.

Abrir o app de novo (Spotlight, Launchpad, Finder) também mostra o painel. Por
esse caminho o item escolhido só vai para a área de transferência, sem colar
sozinho: o ⌘V automático fica para o atalho.

No menu da barra dá para pausar a captura, ligar ou desligar a proteção de
segredos, guardar ou não o que vem de outros aparelhos, trocar o atalho (⇧⌘V,
⌥⌘V, ⌃⌘V, ⌃⌥V), escolher quantos itens guardar (25, 50, 100 ou 200), ligar a
abertura junto com o login e limpar o histórico. Limpar, reduzir o limite e
desligar a proteção pedem confirmação.

## Segredos

Quando o texto copiado parece uma credencial, o Prancheta guarda o item **só
na memória**: ele não vai para o disco, aparece no painel com um ícone de
chave e o conteúdo mascarado (só o prefixo de formatos conhecidos, como
`ghp_••••••••`, ou nada), com o tipo e o tamanho no detalhe, e não pode ser
fixado. O detector olha todos os itens da cópia e todas as representações
(texto, HTML, RTF, URL), não só o texto principal.

Segredos somem do histórico 15min depois de copiados, ao bloquear a tela, ao
pôr o Mac para dormir e quando o app fecha. Ao ser colado de volta, o segredo
vai marcado como confidencial (para outros gerenciadores de histórico não
guardarem), fica só neste Mac (fora do Universal Clipboard) e sai da área de
transferência depois de 60s, se ninguém tiver copiado outra coisa.

São reconhecidos:

- chaves privadas: PEM e OpenSSH, PuTTY, SSH2, OpenVPN, age e PEM em base64
  (como o `client-key-data` do kubeconfig);
- tokens e chaves com formato próprio: AWS, GitHub, GitLab, Slack, Google,
  Stripe, npm, Vault, Rancher, Azure, Docker, Grafana, Atlassian, Sentry,
  chaves `sk-...`, JWTs e webhooks (Slack, Teams, Discord, Telegram);
- cabeçalhos `Authorization` e `Cookie`, URLs com usuário e senha
  (`postgres://app:senha@host`), URLs assinadas e strings de conexão Oracle;
- atribuições em configuração (`.env`, YAML, JSON, XML, `name`/`value` do
  Kubernetes, `setPassword("...")`);
- senhas em linha de comando (`mysql -p...`, `curl -u usuario:senha`,
  `sshpass -p`, `docker login -p`, `--password ...`, entre outros);
- números de cartão (conferindo o dígito verificador);
- valores soltos com cara de credencial: texto gerado ao acaso, senhas no
  estilo `Empresa@2026` e sequências hexadecimais de 32 dígitos ou mais.

Hashes de commit e outros identificadores aleatórios têm a mesma cara de uma
chave de API e também ficam só na memória: na dúvida, o Prancheta erra para
o lado seguro. Mesmo assim a detecção é heurística, e frases-senha de
palavras comuns ou senhas curtas passam como texto comum. Nesses casos use
"Pausar captura" ou apague o item com ⌘⌫.

Ao ligar a proteção (ou ao atualizar para uma versão com detector melhor), o
texto inteiro do histórico já gravado é analisado e o que parecer segredo sai
do disco. Itens fixados ficam como estão; ao desafixar, passam pela análise.

O que é copiado de dentro de gerenciadores de senha não entra no histórico,
mesmo que o app não marque o conteúdo como confidencial (a Apple não marca).
Valem Senhas (inclusive o ícone na barra de menus), Acesso às Chaves, Ajustes
do Sistema, 1Password, Bitwarden, KeePassXC, KeeWeb, LastPass, Dashlane,
Enpass, Proton Pass, Keeper, Strongbox, NordPass e RoboForm. Como a área de
transferência é lida a cada 0.4s, o que for copiado até 1.5s depois de sair
de um deles também fica de fora. Extensões desses apps no navegador não são
reconhecidas pelo app de origem: aí a proteção depende de a extensão marcar o
conteúdo como confidencial ou do detector.

## Outros aparelhos

O que você copia no iPhone, iPad ou em outro Mac chega aqui pelo Universal
Clipboard e continua colável com ⌘V, mas não entra no histórico. Para guardar
também esses itens, ligue "Guardar o que vem de outros aparelhos" no menu.

## Permissão de Acessibilidade

Para **colar sozinho** depois de escolher, o app simula um ⌘V, e o macOS só
permite isso com a permissão de Acessibilidade (Ajustes do Sistema >
Privacidade e Segurança > Acessibilidade). Ela deixa o app enviar teclas e ler
a posição do cursor de texto nos outros apps, por isso é opcional: sem ela, o
item escolhido só vai para a área de transferência e você cola com ⌘V, e o
painel abre junto ao mouse em vez do cursor de texto.

O ⌘V só é enviado se o foco de teclado voltou para o app onde o painel foi
aberto, se a área de transferência ainda tem o item escolhido e depois que as
teclas modificadoras são soltas. Ao abrir, o app confere a própria assinatura;
se algum arquivo dentro dele tiver sido alterado, ele avisa e não cola
sozinho.

Como o app é assinado localmente (ad-hoc), a permissão fica presa à
assinatura (CDHash) daquele build. O `./build.sh --install` zera a permissão
antiga e mostra o CDHash do build novo. Antes de autorizar de novo, confira
que é o mesmo do app instalado:

```bash
codesign -dvvv /Applications/Prancheta.app 2>&1 | grep CDHash
```

Para revogar a permissão:

```bash
tccutil reset Accessibility local.prancheta
```

## Baixar

A versão pronta fica em [Releases](https://github.com/victorarthae/Prancheta/releases).
Ela é compilada pelo GitHub Actions a partir do código público da tag e
publicada com um atestado de origem assinado, que liga o arquivo àquele commit.
Antes de abrir, confira (com o [GitHub CLI](https://cli.github.com)):

```bash
gh attestation verify Prancheta-v*.zip --repo victorarthae/Prancheta
shasum -a 256 -c SHA256SUMS.txt
```

O app é assinado localmente (ad-hoc, com hardened runtime), sem Developer ID
nem notarização da Apple. Depois de descompactar e mover para /Applications,
o macOS bloqueia a primeira abertura: vá em Ajustes do Sistema > Privacidade e
Segurança e clique em Abrir Mesmo Assim. Se preferir não liberar um app de
fora, compile você mesmo, como abaixo.

## Compilar e instalar

Precisa só das Command Line Tools do Xcode (`xcode-select --install`).

```bash
./build.sh            # gera build/Prancheta.app
./build.sh --install  # gera, copia para /Applications e abre
swift test            # testes do detector, da leitura e do índice
```

O `build.sh` compila em release, tira rpaths e símbolos de depuração, assina
com hardened runtime, confere a assinatura e recusa rodar como root. Leia o
diff antes de recompilar código que não é seu: o build novo é o que vai
receber a permissão de Acessibilidade.

O build de depuração (`swift build`) aceita dois ganchos de teste que não
existem no build de release: a variável `PRANCHETA_DATA_DIR` (caminho absoluto
de uma pasta de dados separada) e `--snapshot /caminho/saida.png [--dark]
[--wait segundos]`, que salva uma prévia do painel e encerra (com `--wait`,
captura a área de transferência por esse tempo antes da prévia). Ele não tem
hardened runtime e, rodado pelo terminal, herda as permissões do terminal:
não dê Acessibilidade ao terminal para testar a colagem, use o build.sh.

## Privacidade e segurança

- O histórico fica só no seu Mac, em `~/Library/Application Support/Prancheta/`.
  A pasta é acessível apenas pelo seu usuário (700, arquivos 600), não pode
  ser link simbólico e fica fora do backup do Time Machine. Snapshots locais
  do APFS e ferramentas de backup de terceiros não respeitam essa exclusão, e
  apagar um item não é apagamento seguro.
- O app não usa rede. O que volta para a área de transferência segue as
  regras do macOS, inclusive o Universal Clipboard, exceto os segredos.
- Itens marcados como confidenciais pelo app de origem (convenção
  `org.nspasteboard.ConcealedType`, usada por gerenciadores de senha como
  1Password e KeePassXC) **não** são gravados. Segredos reconhecidos ficam só
  na memória (ver [Segredos](#segredos)).
- O restante do histórico fica em disco sem criptografia própria (a proteção
  é a do FileVault). Um programa rodando com o seu usuário consegue ler esses
  arquivos. Para trocar o conteúdo de um item, ele teria de acertar o resumo
  guardado na captura: o app confere cada item antes de colar e recusa o que
  foi alterado.
- O app pede ao sistema para deixar o painel fora de capturas e
  compartilhamentos de tela. Do macOS 15.4 em diante, apps que usam
  ScreenCaptureKit, espelhamento e AirPlay podem mostrar o painel mesmo
  assim: não abra o histórico enquanto compartilha a tela.
- Imagens copiadas só passam pelo decodificador do sistema (para miniatura e
  dimensões) se forem PNG, JPEG ou TIFF comum. Outros formatos são guardados e
  colados, sem miniatura.
- Os itens não fixados ocupam no máximo 500MB; os mais antigos saem primeiro.
  Um app que grava na área de transferência sem parar é freado: depois de 15
  capturas seguidas, a captura para até a área ficar 3s sem mudar.
- O app de origem mostrado é o que estava em primeiro plano na cópia (ou o
  que o próprio app declara), não uma prova de quem copiou.
- O app é assinado com hardened runtime, o que bloqueia injeção de
  bibliotecas no processo que tem a permissão de Acessibilidade.
- Se o índice do histórico sumir ou ficar ilegível, no todo ou em parte, o app
  reconstrói a lista a partir dos itens em disco (os fixados voltam pelo
  `pins.json`) e nunca apaga itens sem antes conseguir gravar o índice novo.

Veja também o [SECURITY.pt-BR.md](SECURITY.pt-BR.md).

## Desinstalar

```bash
pkill -x Prancheta
rm -rf /Applications/Prancheta.app "$HOME/Library/Application Support/Prancheta"
defaults delete local.prancheta
tccutil reset Accessibility local.prancheta
```

Se tiver ligado "Abrir ao iniciar sessão", desligue antes pelo menu (ou tire
o item em Ajustes do Sistema > Geral > Itens de Início).

## Estrutura

```
Sources/Prancheta/
  AppDelegate.swift       ponto de entrada, menu da barra, escolha de item
  ClipboardMonitor.swift  observa a área de transferência (changeCount)
  Pasteboard.swift        lê/grava o NSPasteboard, classifica e gera miniaturas
  HistoryStore.swift      histórico em memória e persistência em disco
  PanelController.swift   painel flutuante, posição e atalhos de teclado
  HistoryView.swift       interface em SwiftUI
  HotKey.swift            atalho global (Carbon)
  Accessibility.swift     ⌘V simulado, cursor de texto e layout de teclado
  SecretDetector.swift    reconhece credenciais e mascara a prévia
  Settings.swift          preferências
Resources/                Info.plist e traduções (en.lproj, pt-BR.lproj)
Tests/PranchetaTests/     testes (swift test)
scripts/make-icon.swift   gera o ícone
build.sh                  compila, assina e monta o .app
```

## Contribuir

Issues, traduções e pull requests são bem-vindos: veja o [CONTRIBUTING.md](CONTRIBUTING.md)
(em inglês) e o [changelog](CHANGELOG.md).

## Licença

[MIT](LICENSE).
