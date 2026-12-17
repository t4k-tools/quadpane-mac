#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/cache-moduli.zsh
swiftc -module-cache-path "$MODULE_CACHE" Sources/FileOperations.swift Sources/DirectoryContents.swift Sources/DirectorySearch.swift Sources/DirectoryWatcher.swift Sources/PaneSession.swift Sources/UndoJournal.swift Sources/TransferControl.swift Tests/main.swift -o .build/FileOperationsTests
.build/FileOperationsTests
