#!/bin/bash
# Compila Barrido como app universal (Apple silicon + Intel) en build/Barrido.app
#
# Uso:  ./compilar.sh          compila la app
#       ./compilar.sh --zip    además crea build/Barrido.zip (para publicar en Releases)
#
# Solo necesita las herramientas de línea de comandos de Xcode:  xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"

rm -rf build/Barrido.app build/obj
mkdir -p build/Barrido.app/Contents/MacOS build/Barrido.app/Contents/Resources build/obj

for ARQ in arm64 x86_64; do
  echo "Compilando para ${ARQ}…"
  swiftc -O -parse-as-library -swift-version 5 \
    -target "$ARQ-apple-macos26.0" \
    -file-prefix-map "$PWD=." -debug-prefix-map "$PWD=." \
    Sources/*.swift -o "build/obj/Barrido-$ARQ"
done
lipo -create build/obj/Barrido-arm64 build/obj/Barrido-x86_64 -output build/Barrido.app/Contents/MacOS/Barrido

cp Info.plist build/Barrido.app/Contents/

if [ ! -f build/AppIcon.icns ] || [ icono.conf -nt build/AppIcon.icns ]; then
  rm -rf build/AppIcon.iconset
  mkdir -p build/AppIcon.iconset
  # shellcheck disable=SC2046
  swift Recursos/generar_icono.swift build/AppIcon.iconset $(cat icono.conf)
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns build/Barrido.app/Contents/Resources/
[ -f Recursos/desarrollador.png ] && cp Recursos/desarrollador.png build/Barrido.app/Contents/Resources/

# Requisito fijo: macOS reconoce la app por su identificador y conserva los permisos al actualizar.
codesign --force --deep --sign - -r='designated => identifier "io.github.caraya05.barrido"' build/Barrido.app

if [ "${1:-}" = "--zip" ]; then
  rm -f build/Barrido.zip
  ditto -c -k --norsrc --keepParent build/Barrido.app build/Barrido.zip
  echo "Zip: build/Barrido.zip"
fi
echo "Listo: build/Barrido.app"
