#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/module-cache
swiftc -module-cache-path .build/module-cache Sources/FileOperations.swift Sources/DirectoryContents.swift Sources/DirectorySearch.swift Sources/DirectoryWatcher.swift Sources/PaneSession.swift Sources/UndoJournal.swift Sources/TransferControl.swift Tests/main.swift -o .build/FileOperationsTests
.build/FileOperationsTests
