#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/cache-moduli.zsh
mkdir -p dist/QuadPane.app/Contents/MacOS dist/QuadPane.app/Contents/Resources
if [[ ! -f Resources/QuadPane.icns || Resources/QuadPane.png -nt Resources/QuadPane.icns ]]; then
    zsh scripts/build-icon.sh
fi
swiftc -O -module-cache-path "$MODULE_CACHE" -target "$(uname -m)-apple-macosx13.0" -framework AppKit Sources/*.swift -o dist/QuadPane.app/Contents/MacOS/QuadPane
cp Resources/Info.plist dist/QuadPane.app/Contents/Info.plist
cp Resources/QuadPane.icns Resources/QuadPane.png Resources/QuadPane-Guida.html dist/QuadPane.app/Contents/Resources/
codesign --force --sign - dist/QuadPane.app
echo "App creata: $PWD/dist/QuadPane.app"
