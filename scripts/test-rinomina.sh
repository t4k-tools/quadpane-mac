#!/bin/zsh
# Controllo di regressione: la compilazione deve riuscire anche dopo aver
# rinominato o spostato la cartella del progetto. La cache dei moduli Swift
# registra il percorso assoluto in cui è stata creata; se resta quella vecchia,
# swiftc si ferma con "was compiled with module cache path ...".
set -euo pipefail
cd "$(dirname "$0")/.."

lavoro="$(mktemp -d)"
trap 'rm -rf "$lavoro"' EXIT

# Copia dei soli file necessari alla compilazione dei test
mkdir -p "$lavoro/prima"
cp -R Sources Tests scripts "$lavoro/prima/"

echo "== Compilazione nella cartella originale"
zsh "$lavoro/prima/scripts/test.sh" >/dev/null

# Stessa cartella, stessa cache, nuovo nome
mv "$lavoro/prima" "$lavoro/dopo"

echo "== Compilazione dopo la rinomina"
if zsh "$lavoro/dopo/scripts/test.sh" >/dev/null; then
    echo "PASS: la cache di compilazione sopravvive alla rinomina della cartella"
else
    echo "FAIL: la compilazione non riesce dopo la rinomina della cartella" >&2
    exit 1
fi
