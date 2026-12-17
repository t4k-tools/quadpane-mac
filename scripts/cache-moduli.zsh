# Da includere con `source` negli script di compilazione, dopo il `cd` nella
# radice del progetto. Prepara .build/module-cache e imposta MODULE_CACHE.
#
# La cache dei moduli Swift registra il percorso assoluto in cui è stata
# creata: dopo una rinomina o uno spostamento della cartella swiftc la rifiuta.
# Il percorso di creazione viene annotato in un file accanto alla cache; se non
# corrisponde a quello attuale, oppure manca, la cache viene ricreata da zero.

MODULE_CACHE="$PWD/.build/module-cache"
_cache_percorso_file="$PWD/.build/module-cache.percorso"

if [[ ! -f "$_cache_percorso_file" || "$(<"$_cache_percorso_file")" != "$MODULE_CACHE" ]]; then
    rm -rf "$MODULE_CACHE"
    mkdir -p "$MODULE_CACHE"
    print -r -- "$MODULE_CACHE" > "$_cache_percorso_file"
fi

unset _cache_percorso_file
