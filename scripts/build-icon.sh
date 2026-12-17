#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/cache-moduli.zsh
mkdir -p .build/QuadPane.iconset
for logical_size in 16 32 128 256 512; do
    sips -z "$logical_size" "$logical_size" Resources/QuadPane.png --out ".build/QuadPane.iconset/icon_${logical_size}x${logical_size}.png" >/dev/null
    retina_size=$((logical_size * 2))
    sips -z "$retina_size" "$retina_size" Resources/QuadPane.png --out ".build/QuadPane.iconset/icon_${logical_size}x${logical_size}@2x.png" >/dev/null
done
if ! iconutil -c icns .build/QuadPane.iconset -o Resources/QuadPane.icns; then
    swiftc -module-cache-path "$MODULE_CACHE" scripts/package-icon.swift -o .build/package-icon
    .build/package-icon .build/QuadPane.iconset Resources/QuadPane.icns
fi
echo "Icona macOS creata: Resources/QuadPane.icns"
