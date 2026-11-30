# Segurança

[English](SECURITY.md) · **Português**

## Versão suportada

A branch `main` e a release mais recente. A release é compilada pelo GitHub
Actions a partir da tag, com o mesmo `build.sh`, e sai com um atestado de
origem assinado (`gh attestation verify`) e o SHA-256 do arquivo. Quem
preferir pode compilar na própria máquina.

## Como reportar uma vulnerabilidade

Use o reporte privado do GitHub: aba **Security** do repositório, botão
**Report a vulnerability**. Não abra issue pública para falha de segurança.

## Modelo de ameaça

Um histórico da área de transferência junta num lugar só o que passou por ela:
senhas, tokens, dados pessoais. O Prancheta tenta reduzir quanto disso fica
guardado e por quanto tempo, sem depender de rede.

O que ele protege:

- **Outros usuários do mesmo Mac**: a pasta de dados é 700 e os arquivos 600,
  e a pasta não pode ser link simbólico nem pertencer a outro usuário.
- **Cópias para fora da máquina**: o histórico fica fora do backup do Time
  Machine, e segredos devolvidos à área de transferência não vão para o
  Universal Clipboard. O que chega de outros aparelhos não é guardado (a menos
  que você ligue a opção).
- **Segredos em disco**: credenciais reconhecidas e o que vem de gerenciadores
  de senha não são gravados; segredos expiram em 15min e somem ao bloquear a
  tela.
- **Injeção de código no processo com Acessibilidade**: hardened runtime,
  conferência da própria assinatura na abertura e permissão presa ao CDHash
  de cada build.
- **Colagem indevida**: o ⌘V automático só sai pelo atalho, para o app onde o
  painel abriu, com o mesmo conteúdo escolhido; outro processo não consegue
  abrir o painel em segundo plano.
- **Conteúdo hostil copiado**: regex do detector com custo linear, imagens só
  em PNG, JPEG e TIFF comum, limites de tamanho e de ritmo, leitura fora da
  thread principal.

O que ele não protege:

- **Programa rodando com o seu usuário (ou como root)**: consegue ler a pasta
  de dados, a área de transferência e a memória do app. O histórico não tem
  criptografia própria; a proteção em repouso é a do FileVault.
- **Segredo em formato que o detector não conhece**: frase-senha de palavras
  comuns, senha curta, segredo dentro de imagem. Esses vão para o disco como
  item comum.
- **Captura de tela no macOS 15.4 ou mais novo**: o painel pede para ficar
  fora de capturas, mas ScreenCaptureKit, espelhamento e AirPlay podem
  mostrá-lo.
- **Snapshots locais do APFS e backup de terceiros**: não respeitam a exclusão
  do Time Machine, e apagar um item não é apagamento seguro.
- **Extensões de gerenciador de senha no navegador**: não são reconhecidas
  pelo app de origem.
- **Notarização da Apple**: o app não tem Developer ID nem notarização. A
  confiança no binário baixado vem do atestado de origem e do código aberto,
  e a primeira abertura precisa ser liberada à mão.
