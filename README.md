<div align="center">
  <img src="Resources/QuadPane.png" alt="Icona QuadPane" width="128" height="128">
  <h1>QuadPane per macOS</h1>
  <p>Un gestore file nativo con quattro pannelli indipendenti, schede e strumenti per lavorare con le immagini.</p>
  <p><strong>Versione 0.3.2</strong> · Swift / AppKit · macOS 13+ · Build verificata su Apple Silicon</p>
</div>

QuadPane permette di tenere più cartelle affiancate, copiare e spostare file fra pannelli, consultare immagini e documenti e ritrovare le proprie cartelle di lavoro agli avvii successivi.

Il progetto si ispira alla vista multipannello di Q-Dir. È un'applicazione indipendente, scritta per macOS, e non incorpora il programma Windows né richiede il suo installer.

## Novità 0.3.2

- Il campo del percorso non viene più cancellato dall'aggiornamento automatico mentre scrivi.
- La finestra si riapre nella posizione in cui l'avevi lasciata.
- Nuovo menu **Pannelli** con `⌘1` … `⌘4`: passi da un pannello all'altro anche nei layout a uno o due pannelli.
- Il selettore di destinazione mostra il nome della cartella, segna i pannelli nascosti e non permette di scegliere il pannello attivo.
- Le chiavette e i dischi FAT32 o exFAT sono supportati come nel Finder: copia, spostamento e rinomina controllano che il nome sia libero e non sovrascrivono mai.
- Messaggi al singolare quando c'è un solo elemento («Spostare 1 elemento?»).
- La cache di compilazione si rigenera da sola se la cartella del progetto viene rinominata o spostata.

## Funzioni

| Area | Cosa puoi fare |
| --- | --- |
| Pannelli | Scegliere layout da uno, due o quattro riquadri, ingrandire temporaneamente quello attivo e passare da un pannello all'altro con `⌘1` … `⌘4`. |
| Schede | Tenere più cartelle aperte nello stesso pannello, ciascuna con cronologia, filtro, selezione, posizione e vista proprie. |
| Preferiti | Aggiungere e aprire rapidamente le cartelle frequenti da un menu condiviso fra i pannelli. |
| File | Creare cartelle, copiare, spostare, rinominare e inviare elementi al Cestino; trascinare file fra pannelli o dal Finder. |
| Ripristino | Annullare operazioni completate durante la sessione, con conferma e controllo dei conflitti. |
| Immagini | Passare dall'elenco alle miniature regolabili e usare Quick Look con la barra spaziatrice. |
| Apertura | Scegliere un programma con **Apri con**, usare **Altra applicazione…** e copiare il percorso completo con **Copia path**. |
| Pixea | Aprire immagini selezionate oppure tutte le immagini della cartella in [Pixea](https://www.imagetasks.com/pixea/), quando installato. |
| Ricerca | Cercare nelle sottocartelle combinando nome, estensioni, dimensioni e date di modifica. |
| Aggiornamento | Rilevare modifiche alle cartelle e aggiornare periodicamente i metadati dei pannelli visibili. |
| Aspetto | Scegliere tema scuro oppure chiaro con superfici grigio medio. |
| Guida | Aprire una guida locale con 18 sezioni, indice, ricerca e stampa/PDF attraverso il pulsante **?**. |

## Requisiti

- Un Mac con macOS 13 o successivo.
- I Command Line Tools di Apple, con il compilatore Swift.
- Pixea è facoltativo: le altre funzioni non lo richiedono.

La compilazione è stata verificata su Apple Silicon con macOS 27.2.1. Lo script genera l'app per l'architettura del Mac in uso; la compilazione su Intel e le altre versioni di macOS richiedono un collaudo dedicato.

Non servono pacchetti Swift esterni né Xcode completo. Se i Command Line Tools non sono installati, puoi richiederne l'installazione con:

```sh
xcode-select --install
```

## Compilazione e avvio

```sh
git clone https://github.com/t4k-tools/quadpane-mac.git
cd quadpane-mac
zsh scripts/build.sh
open dist/QuadPane.app
```

Il risultato è `dist/QuadPane.app`, che puoi copiare in Applicazioni. Questo repository contiene i sorgenti e le risorse; l'app compilata e la cartella `dist/` non sono versionate.

La build locale usa una firma **ad hoc**. Non è una distribuzione firmata con Developer ID o notarizzata da Apple.

## Primi passi

1. Apri la cartella di partenza nel pannello 1 usando l'icona della cartella o inserendo un percorso e premendo Invio.
2. Apri la cartella di arrivo nel pannello 2.
3. Seleziona i file nel primo pannello: il punto colorato identifica il pannello attivo.
4. Scegli **Pannello 2** nel selettore della barra superiore, poi premi **Copia →** o **Sposta →**.
5. Controlla i percorsi effettivi nella conferma prima di avviare l'operazione.

Per tenere aperta un'altra cartella nello stesso riquadro, premi **+** nella barra delle schede, poi scegli la cartella. Passare fra le schede di un pannello non cambia gli altri pannelli.

Le miniature sono opzionali. Se lo spazio è poco, usa **Ingrandisci attivo** oppure il layout a uno o due pannelli.

## Guida completa

Premi **?** in alto a destra oppure scegli **Aiuto → Guida di QuadPane**. La guida si apre nel browser predefinito, funziona senza connessione e include esempi, scorciatoie e risposte ai problemi più comuni.

Puoi anche scaricare il repository e aprire direttamente [Resources/QuadPane-Guida.html](Resources/QuadPane-Guida.html). GitHub mostra il sorgente HTML: per leggere la pagina impaginata, apri il file locale nel browser insieme alle risorse del progetto.

## Scorciatoie

| Tasti | Azione |
| --- | --- |
| `⌘1` … `⌘4` | Rendi attivo il pannello 1, 2, 3 o 4. |
| `⌘T` | Nuova scheda nel pannello attivo. |
| `⌘W` | Chiudi la scheda; con una sola scheda, chiudi la finestra. |
| `⌘O` | Scegli una cartella. |
| `⌘N` | Crea una cartella. |
| `⌘F` | Cerca nelle sottocartelle. |
| `⌘R` | Aggiorna i pannelli o ripeti le ricerche aperte. |
| `Spazio` | Apri o chiudi Quick Look con il focus sulla lista o sulle miniature. |
| `⌘Z` | Annulla l'ultima operazione registrata sui file; in un campo di testo annulla la modifica al testo. |
| `⌘?` | Apri la guida. |
| `⌘Q` | Esci dall'app. |

## Come vengono gestiti i file

- **Nessuna sovrascrittura automatica:** un nome già presente interrompe il gruppo di operazioni; gli elementi precedentemente completati rimangono nella destinazione.
- **Copie complete prima della pubblicazione:** l'app prepara la copia in una cartella temporanea nella destinazione e assegna il nome finale soltanto al termine. Se la pulizia dopo un errore fallisce, il messaggio indica il percorso rimasto.
- **Spostamenti fra volumi:** viene completata prima la copia, poi rimossa l'origine. Un problema nella rimozione viene segnalato esplicitamente.
- **Annullamento in corso:** il pulsante della barra inferiore richiede l'interruzione. Una chiamata di sistema bloccata su un disco può ritardarne l'esecuzione.
- **Ripristino dopo il completamento:** il menu Modifica conserva fino a 20 gruppi durante la sessione. Copie e cartelle create vengono spostate nel Cestino, comprese eventuali modifiche successive. Rinomine, spostamenti ed elementi nel Cestino tornano al percorso originale quando possibile, senza sostituire altri file.
- **Collegamenti simbolici:** vengono copiati e spostati come collegamenti. Quelli a cartelle sono navigabili; la ricerca ricorsiva non li attraversa.

Il ripristino si ferma se l'elemento è stato sostituito o se la destinazione originale è occupata. La cronologia degli annullamenti non sopravvive all'uscita dall'app e non è disponibile il comando Ripeti.

I file vengono gestiti con i permessi dell'utente corrente. macOS può richiedere accesso a cartelle protette e volumi esterni.

## Verifiche

```sh
zsh scripts/test.sh
zsh scripts/test-fat32.sh
zsh scripts/test-rinomina.sh
```

La suite esegue **64 controlli di regressione** in cartelle temporanee dedicate. Copre copie e spostamenti, conflitti, pulizia delle copie fallite, interruzione durante la copia, collegamenti simbolici, rinomine, ricerca, persistenza delle schede, monitoraggio e protezioni del ripristino. Il Cestino dei test di ripristino è simulato in una sottocartella temporanea.

`test-fat32.sh` crea un'immagine disco FAT32 di prova nella cartella `.build/`, la monta, esegue copia, spostamento, rinomina, conflitti e annullamento e la smonta: non usa nessuna chiavetta.

Per una verifica iniziale della finestra, da una sessione grafica macOS:

```sh
dist/QuadPane.app/Contents/MacOS/QuadPane --smoke-test
```

Compilazione, firma ad hoc, struttura del pacchetto, risorse dell'icona e collegamenti della guida sono stati controllati. I test automatici non sostituiscono il collaudo delle interazioni grafiche: alcune funzioni recenti richiedono ulteriori prove manuali.

## Limiti attuali

- Versione iniziale: non è una replica completa di Q-Dir.
- Ricerca limitata a 10.000 risultati, senza attraversare pacchetti o collegamenti a cartelle.
- I risultati di ricerca si aggiornano con `⌘R`; il monitoraggio automatico riguarda le cartelle aperte.
- Filtro, ordinamento e costruzione delle celle lavorano sul thread grafico: elenchi eccezionalmente grandi possono rallentarli.
- Mancano Ripeti, percentuale complessiva e stima del tempo residuo dei trasferimenti.
- Trasferimenti fra volumi, errori di rete e arresti forzati non hanno un collaudo completo. Un arresto forzato può lasciare dati temporanei.
- La pubblicazione esclusiva dei file richiede il supporto di `renamex_np` / `RENAME_EXCL` sul filesystem di destinazione. Sui volumi che non lo offrono, come FAT32 o exFAT, QuadPane si comporta come il Finder: controlla che il nome sia libero e poi rinomina, senza mai sovrascrivere. Resta una finestra minima fra controllo e rinomina in cui un altro programma potrebbe creare lo stesso nome.
- Non è disponibile una distribuzione universale firmata e notarizzata.

## Struttura del progetto

```text
Sources/                 Applicazione Swift / AppKit e logica dei file
Resources/               Icona, metadati e guida locale
Resources/Icon/          Riferimento e provenienza della grafica
Tests/                   Controlli di regressione (Tests/fat32 per la prova su FAT32)
scripts/build.sh         Compilazione e confezionamento dell'app
scripts/test.sh          Compilazione ed esecuzione dei test
scripts/test-fat32.sh    Prova su un'immagine FAT32 di prova (copia, rinomina, annullamento)
scripts/test-rinomina.sh Verifica che la compilazione sopravviva alla rinomina della cartella
scripts/cache-moduli.zsh Cache dei moduli Swift, rigenerata se la cartella cambia percorso
scripts/build-icon.sh    Generazione dell'icona ICNS
scripts/package-icon.swift  Confezionamento ICNS alternativo
```

L'icona deriva da un'immagine fornita per il progetto, adattata con lo strumento integrato `image_gen`. Sono disponibili il [master PNG](Resources/QuadPane.png), il [file ICNS](Resources/QuadPane.icns) e la [provenienza con il prompt utilizzato](Resources/Icon/Generation.txt).

Per rigenerare l'icona dopo aver aggiornato il master:

```sh
zsh scripts/build-icon.sh
zsh scripts/build.sh
```

QuadPane è indipendente da Q-Dir, SoftwareOK, Pixea e Apple. I rispettivi nomi identificano i programmi e le piattaforme citati.
