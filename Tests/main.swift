import Foundation

setbuf(stdout, nil)

let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("QuadPane-tests-\(UUID().uuidString)")
try fm.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: root) }
let source = root.appendingPathComponent("source")
let target = root.appendingPathComponent("target")
try fm.createDirectory(at: source, withIntermediateDirectories: true)
try fm.createDirectory(at: target, withIntermediateDirectories: true)
let original = source.appendingPathComponent("prova.txt")
try Data("contenuto originale".utf8).write(to: original)
func expectFailure(_ message: String, _ operation: () throws -> Void) {
    do { try operation(); fatalError("FAIL: \(message)") }
    catch { print("PASS: \(message)") }
}
try FileOperations.transfer(original, to: target, move: false)
assert(fm.fileExists(atPath: original.path))
let copiedData = try Data(contentsOf: target.appendingPathComponent("prova.txt"))
let originalData = try Data(contentsOf: original)
assert(copiedData == originalData)
print("PASS: copia preserva origine e contenuto")
expectFailure("collisione senza sovrascrittura") { try FileOperations.transfer(original, to: target, move: false) }
expectFailure("spostamento nella stessa cartella rifiutato") { try FileOperations.transfer(original, to: source, move: true) }
expectFailure("cartella dentro se stessa rifiutata") { try FileOperations.transfer(source, to: source, move: false) }
let nested = source.appendingPathComponent("nested")
try fm.createDirectory(at: nested, withIntermediateDirectories: true)
expectFailure("cartella in una discendente rifiutata") { try FileOperations.transfer(source, to: nested, move: true) }
let alias = root.appendingPathComponent("alias")
try fm.createSymbolicLink(at: alias, withDestinationURL: nested)
expectFailure("discendente tramite symlink rifiutata") { try FileOperations.transfer(source, to: alias, move: false) }
for name in ["", ".", "..", "../altro", "a/b", "a:b", "a\0b"] {
    expectFailure("nome non valido \(name.debugDescription)") { _ = try FileOperations.child(named: name, in: root) }
}
let moving = source.appendingPathComponent("spostami.txt")
try Data("spostamento".utf8).write(to: moving)
try FileOperations.transfer(moving, to: target, move: true)
assert(!fm.fileExists(atPath: moving.path))
assert(fm.fileExists(atPath: target.appendingPathComponent("spostami.txt").path))
print("PASS: spostamento")
let folder = source.appendingPathComponent("cartella")
try fm.createDirectory(at: folder, withIntermediateDirectories: true)
try Data("annidato".utf8).write(to: folder.appendingPathComponent("file.txt"))
try FileOperations.transfer(folder, to: target, move: false)
assert(fm.fileExists(atPath: target.appendingPathComponent("cartella/file.txt").path))
print("PASS: copia ricorsiva cartella")
let failingFolder = source.appendingPathComponent("cartella-illeggibile")
try fm.createDirectory(at: failingFolder, withIntermediateDirectories: true)
let good = failingFolder.appendingPathComponent("a-leggibile.txt")
let unreadable = failingFolder.appendingPathComponent("b-illeggibile.txt")
try Data("ok".utf8).write(to: good)
try Data("privato".utf8).write(to: unreadable)
try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: unreadable.path)
expectFailure("copia incompleta rifiutata") { try FileOperations.transfer(failingFolder, to: target, move: false) }
assert(!fm.fileExists(atPath: target.appendingPathComponent(failingFolder.lastPathComponent).path))
let afterFailure = try fm.contentsOfDirectory(atPath: target.path)
assert(!afterFailure.contains(where: { $0.hasPrefix(".quadpane-") }))
try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: unreadable.path)
try FileOperations.transfer(failingFolder, to: target, move: false)
assert(fm.fileExists(atPath: target.appendingPathComponent("cartella-illeggibile/b-illeggibile.txt").path))
print("PASS: errore ripulito e copia ripetibile")
let hiddenFile = folder.appendingPathComponent(".nascosto")
try Data().write(to: hiddenFile)
let normalContents = try DirectoryContents.read(folder, showHidden: false)
let allContents = try DirectoryContents.read(folder, showHidden: true)
assert(normalContents.map { $0.url.lastPathComponent } == ["file.txt"])
assert(Set(allContents.map { $0.url.lastPathComponent }) == Set(["file.txt", ".nascosto"]))
expectFailure("navigazione verso file rifiutata") { _ = try DirectoryContents.read(original, showHidden: false) }
print("PASS: lettura directory, metadati e file nascosti")
let cancelled = TransferControl(); cancelled.cancel()
expectFailure("trasferimento annullato prima dell'avvio") { try FileOperations.transfer(original, to: root, move: false, control: cancelled) }
assert(!fm.fileExists(atPath: root.appendingPathComponent(original.lastPathComponent).path))
let large = source.appendingPathComponent("grande.bin")
try Data(repeating: 42, count: 8 * 1024 * 1024).write(to: large)
let midCopyCancellation = TransferControl { token in if token.progress.bytes > 0 { token.cancel() } }
expectFailure("annullamento durante i dati del file") { try FileOperations.transfer(large, to: target, move: false, control: midCopyCancellation) }
assert(midCopyCancellation.isCancelled)
assert(!fm.fileExists(atPath: target.appendingPathComponent(large.lastPathComponent).path))
let afterCancellation = try fm.contentsOfDirectory(atPath: target.path)
assert(!afterCancellation.contains(where: { $0.hasPrefix(".quadpane-") }))
assert(fm.fileExists(atPath: large.path))
print("PASS: annullamento senza destinazione parziale e origine preservata")
let renameSource = source.appendingPathComponent("documento.txt")
try Data("rinomina".utf8).write(to: renameSource)
let renamed = try FileOperations.rename(renameSource, name: "Documento.txt")
let afterRename = try fm.contentsOfDirectory(atPath: source.path)
assert(afterRename.contains("Documento.txt") && !afterRename.contains("documento.txt"))
let renamedContent = try Data(contentsOf: renamed)
assert(renamedContent == Data("rinomina".utf8))
expectFailure("rinomina non sostituisce un altro file") { try FileOperations.rename(renamed, name: original.lastPathComponent) }
let preservedOriginal = try Data(contentsOf: original)
assert(preservedOriginal == originalData && fm.fileExists(atPath: renamed.path))
print("PASS: rinomina maiuscole/minuscole e collisioni")
let link = source.appendingPathComponent("collegamento")
try fm.createSymbolicLink(at: link, withDestinationURL: target)
try FileOperations.transfer(link, to: target, move: false)
let copiedLink = target.appendingPathComponent(link.lastPathComponent)
assert((try? fm.destinationOfSymbolicLink(atPath: copiedLink.path)) == target.path)
let linkEntries = try DirectoryContents.read(source, showHidden: false)
assert(linkEntries.contains(where: { $0.url.path == link.path && $0.directory }))
_ = try DirectoryContents.read(link, showHidden: false)
print("PASS: copia collegamento verso la cartella puntata e navigazione interna")
let broken = source.appendingPathComponent("collegamento-interrotto")
try fm.createSymbolicLink(atPath: broken.path, withDestinationPath: "inesistente")
try FileOperations.transfer(broken, to: target, move: true)
assert((try? fm.destinationOfSymbolicLink(atPath: target.appendingPathComponent(broken.lastPathComponent).path)) == "inesistente")
assert((try? fm.destinationOfSymbolicLink(atPath: broken.path)) == nil)
print("PASS: spostamento collegamento interrotto")
let collision = source.appendingPathComponent("collisione.txt")
try Data("preserva".utf8).write(to: collision)
let collisionDestination = target.appendingPathComponent(collision.lastPathComponent)
try fm.createSymbolicLink(atPath: collisionDestination.path, withDestinationPath: "inesistente")
expectFailure("collisione con collegamento interrotto") { try FileOperations.transfer(collision, to: target, move: false) }
assert((try? fm.destinationOfSymbolicLink(atPath: collisionDestination.path)) == "inesistente")
let sample = [Entry(url: source.appendingPathComponent("beta.txt"), directory: false, size: 2, modified: nil), Entry(url: source.appendingPathComponent("alfa.txt"), directory: false, size: 1, modified: nil)]
let selectedURL = sample[0].url
let sorted = DirectoryContents.filtered(sample, query: "", sortKey: "name", ascending: true)
let selectionAfterSort = DirectoryContents.selectionIndexes(in: sorted, selected: [selectedURL])
assert(selectionAfterSort == IndexSet(integer: 1) && sorted[selectionAfterSort.first!].url == selectedURL)
let filtered = DirectoryContents.filtered(sample, query: "beta", sortKey: "name", ascending: true)
let selectionAfterFilter = DirectoryContents.selectionIndexes(in: filtered, selected: [selectedURL])
assert(selectionAfterFilter == IndexSet(integer: 0) && filtered[selectionAfterFilter.first!].url == selectedURL)
let withoutSelected = DirectoryContents.filtered(sample, query: "alfa", sortKey: "name", ascending: true)
assert(DirectoryContents.selectionIndexes(in: withoutSelected, selected: [selectedURL]).isEmpty)
let kindSample = [Entry(url: source.appendingPathComponent("b.txt"), directory: false, size: 1, modified: nil, kind: "Testo"), Entry(url: source.appendingPathComponent("a.pdf"), directory: false, size: 1, modified: nil, kind: "PDF"), Entry(url: source.appendingPathComponent("a.txt"), directory: false, size: 1, modified: nil, kind: "Testo"), Entry(url: source.appendingPathComponent("cartella"), directory: true, size: 0, modified: nil, kind: "Cartella")]
let byKind = DirectoryContents.filtered(kindSample, query: "", sortKey: "kind", ascending: true).map { $0.url.lastPathComponent }
assert(byKind == ["cartella", "a.pdf", "a.txt", "b.txt"])
let byKindDesc = DirectoryContents.filtered(kindSample, query: "", sortKey: "kind", ascending: false).map { $0.url.lastPathComponent }
assert(byKindDesc == ["cartella", "b.txt", "a.txt", "a.pdf"])
print("PASS: ordinamento per tipo")
print("PASS: ordinamento e filtro preservano l'identità selezionata senza selezionare altri file")
let racing = source.appendingPathComponent("conflitto-durante-copia.bin")
try Data(repeating: 7, count: 1024 * 1024).write(to: racing)
let racingDestination = target.appendingPathComponent(racing.lastPathComponent)
let collisionDuringCopy = TransferControl { token in
    if token.progress.bytes > 0 { try? Data("file concorrente".utf8).write(to: racingDestination, options: .withoutOverwriting) }
}
expectFailure("destinazione creata durante la copia non sostituita") { try FileOperations.transfer(racing, to: target, move: false, control: collisionDuringCopy) }
let racingContent = try Data(contentsOf: racingDestination)
assert(racingContent == Data("file concorrente".utf8))
let finalTargetContents = try fm.contentsOfDirectory(atPath: target.path)
assert(!finalTargetContents.contains(where: { $0.hasPrefix(".quadpane-") }))
print("PASS: conflitto concorrente preservato e dati temporanei ripuliti")
let metadata = source.appendingPathComponent("metadati.txt")
try Data("metadati".utf8).write(to: metadata)
let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
try fm.setAttributes([.posixPermissions: 0o640, .modificationDate: timestamp], ofItemAtPath: metadata.path)
try FileOperations.transfer(metadata, to: target, move: false)
let metadataAttributes = try fm.attributesOfItem(atPath: target.appendingPathComponent(metadata.lastPathComponent).path)
assert((metadataAttributes[.posixPermissions] as? NSNumber)?.intValue == 0o640)
assert(abs((metadataAttributes[.modificationDate] as! Date).timeIntervalSince(timestamp)) < 1)
print("PASS: copia preserva permessi e data di modifica")
let reversible = source.appendingPathComponent("annullabile.txt")
try Data("ripristina".utf8).write(to: reversible)
let moveOutcome = try FileOperations.transfer(reversible, to: target, move: true)
assert(moveOutcome.undo != nil)
let undoneMove = try moveOutcome.undo!.perform(control: TransferControl())
assert(undoneMove.warnings.isEmpty)
assert(fm.fileExists(atPath: reversible.path) && !fm.fileExists(atPath: target.appendingPathComponent(reversible.lastPathComponent).path))
print("PASS: annullamento di uno spostamento")
let caseOriginal = source.appendingPathComponent("minuscolo.txt")
try Data("case undo".utf8).write(to: caseOriginal)
let caseChanged = try FileOperations.rename(caseOriginal, name: "Minuscolo.txt")
let caseUndo = try UndoStep(source: caseChanged, destination: caseOriginal)
let undoneCase = try caseUndo.perform(control: TransferControl())
assert(undoneCase.warnings.isEmpty)
let caseNames = try fm.contentsOfDirectory(atPath: source.path)
assert(caseNames.contains("minuscolo.txt") && !caseNames.contains("Minuscolo.txt"))
print("PASS: annullamento rinomina maiuscole/minuscole")
let blocked = try FileOperations.transfer(reversible, to: target, move: true)
try Data("nuovo originale".utf8).write(to: reversible)
expectFailure("annullamento non sostituisce un nuovo originale") { _ = try blocked.undo!.perform(control: TransferControl()) }
let unchangedNew = try Data(contentsOf: reversible)
assert(unchangedNew == Data("nuovo originale".utf8))
let replaced = target.appendingPathComponent("sostituito.txt")
try Data("vecchio".utf8).write(to: replaced)
let staleUndo = try UndoStep(source: replaced, destination: source.appendingPathComponent("ripristinato.txt"))
let backup = target.appendingPathComponent("vecchio-conservato.txt")
try fm.moveItem(at: replaced, to: backup)
try Data("nuovo".utf8).write(to: replaced)
expectFailure("annullamento rifiuta un elemento sostituito") { _ = try staleUndo.perform(control: TransferControl()) }
print("PASS: identità e conflitti protetti nel ripristino")
let searching = root.appendingPathComponent("ricerca")
try fm.createDirectory(at: searching.appendingPathComponent("livello"), withIntermediateDirectories: true)
let wanted = searching.appendingPathComponent("livello/foto.jpg")
try Data(repeating: 1, count: 100).write(to: wanted)
try fm.setAttributes([.modificationDate: timestamp], ofItemAtPath: wanted.path)
try Data("testo".utf8).write(to: searching.appendingPathComponent("altro.txt"))
try Data("hidden".utf8).write(to: searching.appendingPathComponent(".segreto.jpg"))
let outside = root.appendingPathComponent("fuori-ricerca")
try fm.createDirectory(at: outside, withIntermediateDirectories: true)
try Data("outside".utf8).write(to: outside.appendingPathComponent("non-includere.jpg"))
try fm.createSymbolicLink(at: searching.appendingPathComponent("link-esterno"), withDestinationURL: outside)
let options = SearchOptions(name: "foto", extensions: ["jpg"], minBytes: 90, maxBytes: 110, modifiedAfter: timestamp.addingTimeInterval(-1), modifiedBefore: timestamp.addingTimeInterval(1))
let results = try DirectorySearch.find(in: searching, options: options, showHidden: false, control: TransferControl())
assert(results.entries.count == 1 && results.entries[0].url.lastPathComponent == "foto.jpg")
print("PASS: ricerca ricorsiva combina nome, estensione, dimensione e data")
let jpgs = try DirectorySearch.find(in: searching, options: SearchOptions(extensions: ["jpg"]), showHidden: false, control: TransferControl())
assert(jpgs.entries.count == 1)
let hiddenJpgs = try DirectorySearch.find(in: searching, options: SearchOptions(extensions: ["jpg"]), showHidden: true, control: TransferControl())
assert(hiddenJpgs.entries.count == 2)
print("PASS: ricerca gestisce file nascosti e non attraversa collegamenti esterni")
let capped = try DirectorySearch.find(in: searching, options: SearchOptions(), showHidden: true, control: TransferControl(), limit: 1)
assert(capped.truncated && capped.entries.count == 1)
let stoppedSearch = TransferControl(); stoppedSearch.cancel()
expectFailure("ricerca annullabile") { _ = try DirectorySearch.find(in: searching, options: SearchOptions(), showHidden: true, control: stoppedSearch) }
print("PASS: limite dei risultati e annullamento ricerca")
let firstTab = PaneTab(directory: source); firstTab.history = [root]; firstTab.filter = "foto"; firstTab.selectedPaths = [wanted.path]; firstTab.thumbnails = true; firstTab.scrollY = 240
let sessionData = try JSONEncoder().encode(PaneSession(tabs: [firstTab, PaneTab(directory: target)], selectedIndex: 1))
let restoredSession = try JSONDecoder().decode(PaneSession.self, from: sessionData)
assert(restoredSession.tabs.count == 2 && restoredSession.selectedIndex == 1)
assert(restoredSession.tabs[0].history == [root] && restoredSession.tabs[0].filter == "foto" && restoredSession.tabs[0].thumbnails && restoredSession.tabs[0].scrollY == 240)
print("PASS: persistenza di schede, cronologia, filtro, vista e posizione")
let watchedFolder = root.appendingPathComponent("monitoraggio")
try fm.createDirectory(at: watchedFolder, withIntermediateDirectories: true)
var changeObserved = false
let monitor = DirectoryWatcher(url: watchedFolder, onReady: {
    try! Data("evento".utf8).write(to: watchedFolder.appendingPathComponent("nuovo.txt"))
}) { changeObserved = true }
let deadline = Date().addingTimeInterval(3)
while !changeObserved && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
monitor.stop()
assert(changeObserved)
print("PASS: monitoraggio rileva un nuovo file nella cartella")
let copyUndoOutcome = try FileOperations.transfer(original, to: root, move: false)
assert(copyUndoOutcome.undo?.destination == nil && copyUndoOutcome.undo?.source.path == root.appendingPathComponent(original.lastPathComponent).path)
try copyUndoOutcome.undo!.validateIdentity()
print("PASS: annullamento copia registra il risultato e non l'originale")
let simulatedTrash = root.appendingPathComponent("cestino-simulato")
try fm.createDirectory(at: simulatedTrash, withIntermediateDirectories: false)
let originalColonName = source.appendingPathComponent("nome:originale.txt")
let trashedWithSuffix = simulatedTrash.appendingPathComponent("nome-aggiunto.txt")
try Data("ripristino nome".utf8).write(to: trashedWithSuffix)
let restoreExactName = try UndoStep(source: trashedWithSuffix, destination: originalColonName)
let restoreOutcome = try restoreExactName.perform(control: TransferControl())
assert(restoreOutcome.warnings.isEmpty && fm.fileExists(atPath: originalColonName.path) && !fm.fileExists(atPath: trashedWithSuffix.path))
print("PASS: ripristino del nome originale da un percorso diverso")
let exclusiveFolder = try FileOperations.createFolder(named: "nuova-esclusiva", in: source)
assert(fm.fileExists(atPath: exclusiveFolder.path))
print("PASS: creazione cartella esclusiva")
expectFailure("cartella esistente non viene registrata come nuova") { _ = try FileOperations.createFolder(named: "nuova-esclusiva", in: source) }
// Volumi senza rinomina esclusiva (FAT32/exFAT): si ripiega come il Finder, senza mai sovrascrivere.
// `volumeCheck` simula il volume; `exclusiveRename` simula la risposta ENOTSUP del sistema.
let senzaSupporto: (URL) -> Bool = { _ in false }
let conSupporto: (URL) -> Bool = { _ in true }
let volumeOrigine = root.appendingPathComponent("volume-origine")
let volumeDestinazione = root.appendingPathComponent("volume-destinazione")
try fm.createDirectory(at: volumeOrigine, withIntermediateDirectories: true)
try fm.createDirectory(at: volumeDestinazione, withIntermediateDirectories: true)
let fileVolume = volumeOrigine.appendingPathComponent("dato.txt")
try Data("dato".utf8).write(to: fileVolume)
let cartellaVolume = volumeOrigine.appendingPathComponent("cartella-grande")
try fm.createDirectory(at: cartellaVolume, withIntermediateDirectories: true)
try Data("interno".utf8).write(to: cartellaVolume.appendingPathComponent("interno.txt"))

func expectConflict(_ message: String, _ operation: () throws -> Void) {
    do { try operation(); fatalError("FAIL: \(message)") }
    catch let error as NSError {
        guard error.domain == "QuadPane", error.code == 3, error.localizedDescription.contains("Nessun file è stato sostituito.") else {
            fatalError("FAIL: \(message): errore inatteso \(error)")
        }
        print("PASS: \(message)")
    }
}
func contenuto(_ url: URL) -> Data? { try? Data(contentsOf: url) }
func leftovers(in directory: URL) throws -> [String] {
    try fm.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix(".quadpane-") }
}

// Copia, spostamento e rinomina riescono anche senza rinomina esclusiva
try FileOperations.transfer(fileVolume, to: volumeDestinazione, move: false, volumeCheck: senzaSupporto)
try FileOperations.transfer(cartellaVolume, to: volumeDestinazione, move: false, volumeCheck: senzaSupporto)
assert(contenuto(volumeDestinazione.appendingPathComponent("dato.txt")) == Data("dato".utf8))
assert(fm.fileExists(atPath: volumeDestinazione.appendingPathComponent("cartella-grande/interno.txt").path))
assert(fm.fileExists(atPath: fileVolume.path))
let temporanei = try leftovers(in: volumeDestinazione)
assert(temporanei.isEmpty, "rimasti: \(temporanei)")
print("PASS: volume senza supporto: copia di file e cartella, senza residui")
let daSpostare = volumeOrigine.appendingPathComponent("da-spostare.txt")
try Data("spostato".utf8).write(to: daSpostare)
try FileOperations.transfer(daSpostare, to: volumeDestinazione, move: true, volumeCheck: senzaSupporto)
assert(!fm.fileExists(atPath: daSpostare.path) && fm.fileExists(atPath: volumeDestinazione.appendingPathComponent("da-spostare.txt").path))
print("PASS: volume senza supporto: spostamento")
let rinominato = try FileOperations.rename(fileVolume, name: "rinominato.txt", volumeCheck: senzaSupporto)
assert(fm.fileExists(atPath: rinominato.path) && !fm.fileExists(atPath: fileVolume.path))
print("PASS: volume senza supporto: rinomina")

// Conflitto: nessuna sovrascrittura, nessuna modifica, messaggio in italiano
let primo = volumeOrigine.appendingPathComponent("primo.txt")
let secondo = volumeOrigine.appendingPathComponent("secondo.txt")
try Data("primo".utf8).write(to: primo)
try Data("secondo".utf8).write(to: secondo)
expectConflict("volume senza supporto: rinomina su un nome esistente rifiutata") {
    try FileOperations.rename(primo, name: "secondo.txt", volumeCheck: senzaSupporto)
}
assert(contenuto(primo) == Data("primo".utf8) && contenuto(secondo) == Data("secondo".utf8))
print("PASS: volume senza supporto: i due file sono rimasti intatti")
let omonimo = volumeDestinazione.appendingPathComponent("dato.txt")
try Data("diverso".utf8).write(to: volumeOrigine.appendingPathComponent("dato.txt"))
expectConflict("volume senza supporto: copia su un nome esistente rifiutata") {
    try FileOperations.transfer(volumeOrigine.appendingPathComponent("dato.txt"), to: volumeDestinazione, move: false, volumeCheck: senzaSupporto)
}
assert(contenuto(omonimo) == Data("dato".utf8))
let temporaneiDopoConflitto = try leftovers(in: volumeDestinazione)
assert(temporaneiDopoConflitto.isEmpty)
print("PASS: volume senza supporto: la destinazione non è stata sovrascritta")

// Rinomina che cambia solo maiuscole e minuscole: lo stesso elemento non è un conflitto
let maiuscole = volumeOrigine.appendingPathComponent("Maiuscole.txt")
try Data("m".utf8).write(to: maiuscole)
_ = try FileOperations.rename(maiuscole, name: "maiuscole.txt", volumeCheck: senzaSupporto)
let nomiOrigine = try fm.contentsOfDirectory(atPath: volumeOrigine.path)
assert(nomiOrigine.contains("maiuscole.txt") && !nomiOrigine.contains("Maiuscole.txt"), "nomi: \(nomiOrigine)")
print("PASS: volume senza supporto: rinomina solo maiuscole e minuscole")

// ENOTSUP restituito dal sistema: ripiego, mai mostrato all'utente
let rinomina = FileOperations.exclusiveRename
FileOperations.exclusiveRename = { _, _ in ENOTSUP }
let conEnotsup = volumeOrigine.appendingPathComponent("enotsup.txt")
try Data("e".utf8).write(to: conEnotsup)
try FileOperations.transfer(conEnotsup, to: volumeDestinazione, move: false, volumeCheck: conSupporto)
let enotsupRinominato = try FileOperations.rename(conEnotsup, name: "enotsup-nuovo.txt", volumeCheck: conSupporto)
assert(fm.fileExists(atPath: volumeDestinazione.appendingPathComponent("enotsup.txt").path) && fm.fileExists(atPath: enotsupRinominato.path))
print("PASS: ENOTSUP dal sistema: ripiego riuscito per copia e rinomina")
expectConflict("ENOTSUP dal sistema: conflitto rifiutato senza sovrascrivere") {
    try FileOperations.rename(enotsupRinominato, name: "secondo.txt", volumeCheck: conSupporto)
}
// Altri errori: propagati così come sono, senza creare nulla
FileOperations.exclusiveRename = { _, _ in EACCES }
let nonPubblicato = volumeOrigine.appendingPathComponent("non-pubblicato.txt")
try Data("x".utf8).write(to: nonPubblicato)
expectFailure("errore diverso da ENOTSUP: propagato") { try FileOperations.rename(nonPubblicato, name: "altro.txt", volumeCheck: conSupporto) }
assert(fm.fileExists(atPath: nonPubblicato.path) && !fm.fileExists(atPath: volumeOrigine.appendingPathComponent("altro.txt").path))
print("PASS: errore diverso da ENOTSUP: nessun ripiego e nulla creato")
// EEXIST dalla rinomina esclusiva: messaggio di conflitto in italiano
FileOperations.exclusiveRename = { _, _ in EEXIST }
expectConflict("EEXIST dal sistema: messaggio di conflitto in italiano") {
    try FileOperations.rename(nonPubblicato, name: "altro.txt", volumeCheck: conSupporto)
}
FileOperations.exclusiveRename = rinomina

// Con supporto: comportamento di prima (rinomina esclusiva)
try FileOperations.transfer(fileVolume.deletingLastPathComponent().appendingPathComponent("rinominato.txt"), to: volumeDestinazione, move: false, volumeCheck: conSupporto)
let rinominatoDue = try FileOperations.rename(volumeOrigine.appendingPathComponent("rinominato.txt"), name: "con-supporto.txt", volumeCheck: conSupporto)
assert(fm.fileExists(atPath: rinominatoDue.path))
print("PASS: volume con supporto: copia e rinomina come prima")

// Controllo reale sul volume della cartella temporanea e caso illeggibile
assert(FileOperations.volumeSupportsExclusiveRenaming(at: root))
print("PASS: il volume della cartella temporanea supporta la rinomina esclusiva")
assert(!FileOperations.volumeSupportsExclusiveRenaming(at: root.appendingPathComponent("non-esiste")))
print("PASS: chiave non leggibile: supporto considerato assente")

// Ripristino di una rinomina nella stessa cartella, con e senza supporto
let ripristinoNuovo = volumeOrigine.appendingPathComponent("dopo-la-rinomina.txt")
let ripristinoVecchio = volumeOrigine.appendingPathComponent("prima-della-rinomina.txt")
try Data("ripristino".utf8).write(to: ripristinoNuovo)
let ripristino = try UndoStep(source: ripristinoNuovo, destination: ripristinoVecchio)
_ = try ripristino.perform(control: TransferControl(), volumeCheck: senzaSupporto)
assert(fm.fileExists(atPath: ripristinoVecchio.path) && !fm.fileExists(atPath: ripristinoNuovo.path))
print("PASS: volume senza supporto: ripristino di una rinomina")
try Data("occupato".utf8).write(to: ripristinoNuovo)
let ripristinoOccupato = try UndoStep(source: ripristinoVecchio, destination: ripristinoNuovo)
do { _ = try ripristinoOccupato.perform(control: TransferControl(), volumeCheck: senzaSupporto); fatalError("FAIL: ripristino su nome occupato") }
catch let error as NSError { assert(error.code == 3); print("PASS: volume senza supporto: ripristino su nome occupato rifiutato") }
assert(contenuto(ripristinoNuovo) == Data("occupato".utf8))
print("TUTTI I TEST SUPERATI")
