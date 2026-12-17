#!/bin/zsh
# Prova di integrazione su un volume FAT32 reale ma di prova: crea un'immagine disco
# in .build/, la monta dentro .build/ e la smonta alla fine. Non tocca nessuna chiavetta.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -f scripts/cache-moduli.zsh ]]; then
    source scripts/cache-moduli.zsh
else
    MODULE_CACHE="$PWD/.build/module-cache"; mkdir -p "$MODULE_CACHE"
fi

immagine="$PWD/.build/qptest.dmg"
punto="$PWD/.build/qptest-mnt"

pulisci() {
    if mount | grep -q " on $punto "; then hdiutil detach "$punto" -quiet 2>/dev/null || hdiutil detach "$punto" -force -quiet 2>/dev/null || true; fi
    rm -f "$immagine"; rmdir "$punto" 2>/dev/null || true
}
trap pulisci EXIT
pulisci

hdiutil create -size 100m -fs "MS-DOS FAT32" -volname QPTEST -ov "$immagine" >/dev/null
mkdir -p "$punto"
hdiutil attach "$immagine" -mountpoint "$punto" -nobrowse -noautoopen >/dev/null

swiftc -module-cache-path "$MODULE_CACHE" Sources/FileOperations.swift Sources/DirectoryContents.swift Sources/DirectorySearch.swift Sources/DirectoryWatcher.swift Sources/PaneSession.swift Sources/UndoJournal.swift Sources/TransferControl.swift Tests/fat32/main.swift -o .build/FatTests
.build/FatTests "$punto"
