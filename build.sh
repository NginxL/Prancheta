#!/bin/bash
# Compila o Prancheta e monta o Prancheta.app em build/.
# Uso:
#   ./build.sh            só compila e monta o .app
#   ./build.sh --install  também copia para /Applications e abre
set -euo pipefail
# Só ferramentas do sistema, não as de um PATH herdado.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
if [ "$(id -u)" -eq 0 ]; then
    echo "Não rode como root: o app e o histórico são do seu usuário." >&2
    exit 1
fi
cd "$(dirname "$0")"

APP_NAME="Prancheta"
BUNDLE_ID="local.prancheta"
OUT="build/${APP_NAME}.app"
BIN="$OUT/Contents/MacOS/$APP_NAME"

echo "==> Compilando (release)"
swift build -c release --disable-local-rpath
BIN_DIR="$(swift build -c release --show-bin-path)"

if [ ! -f build/AppIcon.icns ]; then
    echo "==> Gerando ícone"
    mkdir -p build/AppIcon.iconset
    swift scripts/make-icon.swift build/icon_1024.png
    for size in 16 32 128 256 512; do
        sips -z $size $size build/icon_1024.png --out "build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z $double $double build/icon_1024.png --out "build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

echo "==> Montando ${OUT}"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$BIN"
cp Resources/Info.plist "$OUT/Contents/Info.plist"
cp build/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"
cp LICENSE "$OUT/Contents/Resources/LICENSE"
# Traduções da interface (inglês; o português é o texto do próprio código).
cp -R Resources/*.lproj "$OUT/Contents/Resources/"

# Sem rpaths (lugares de onde o binário aceitaria carregar bibliotecas) e sem
# símbolos de depuração, que guardam caminhos desta máquina.
for rpath in $(otool -l "$BIN" | awk '/cmd LC_RPATH/{f=1} f && $1=="path"{print $2; f=0}'); do
    install_name_tool -delete_rpath "$rpath" "$BIN"
done
strip -S "$BIN"

echo "==> Assinando (ad-hoc, com hardened runtime)"
# O hardened runtime bloqueia injeção de bibliotecas (DYLD_INSERT_LIBRARIES e
# afins). Sem ele, qualquer processo do usuário poderia rodar código dentro do
# Prancheta e aproveitar a permissão de Acessibilidade concedida a ele.
codesign --force --options runtime --sign - "$OUT"
codesign --verify --strict "$OUT"
# Lê a saída inteira antes de conferir: com pipefail, um grep -q que fecha o
# pipe cedo faria o codesign falhar por SIGPIPE.
SIGN_INFO="$(codesign -dvvv "$OUT" 2>&1)"
case "$SIGN_INFO" in
    *flags=*runtime*) ;;
    *) echo "A assinatura saiu sem hardened runtime." >&2; exit 1 ;;
esac
CDHASH="$(printf '%s\n' "$SIGN_INFO" | sed -n 's/^CDHash=//p')"
echo "    CDHash: $CDHASH"

if [[ "${1:-}" == "--install" ]]; then
    echo "==> Instalando em /Applications"
    pkill -x "$APP_NAME" 2>/dev/null || true
    sleep 0.5
    rm -rf "/Applications/${APP_NAME}.app"
    cp -R "$OUT" /Applications/
    codesign --verify --strict "/Applications/${APP_NAME}.app"
    # A permissão de Acessibilidade fica presa à assinatura de um build
    # específico, e a de um build antigo continua valendo para ele. Zera a
    # permissão para autorizar só este.
    tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || echo "    aviso: não deu para zerar a permissão de Acessibilidade antiga"
    # Outras cópias com o mesmo identificador (builds antigos) podem ter
    # permissão e não ter as proteções deste build.
    mdfind "kMDItemCFBundleIdentifier == '$BUNDLE_ID'" 2>/dev/null | while read -r other; do
        case "$other" in
            "/Applications/${APP_NAME}.app" | "$PWD/$OUT") ;;
            *) echo "    aviso: outra cópia do app em $other (apague se não usar)" ;;
        esac
    done
    open "/Applications/${APP_NAME}.app"
    echo "    Para colar sozinho, adicione o Prancheta em Ajustes do Sistema >"
    echo "    Privacidade e Segurança > Acessibilidade (CDHash $CDHASH)."
fi

echo "==> Pronto: $OUT"
