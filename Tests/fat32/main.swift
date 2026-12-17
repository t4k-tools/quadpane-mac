import Foundation

// Prova di integrazione su un volume FAT32 reale. Riceve come argomento il punto di
// montaggio di un'immagine disco di prova (vedi scripts/test-fat32.sh): non va mai
// lanciata su una chiavetta vera. Le righe INFO riportano osservazioni, non controlli.

setbuf(stdout, nil)
let fm = FileManager.default
guard CommandLine.arguments.count == 2 else { fatalError("Uso: FatTests <punto di montaggio del volume FAT32 di prova>") }
let volume = URL(fileURLWithPath: CommandLine.arguments[1])
guard volume.path.contains("qptest") else { fatalError("Rifiuto di lavorare su un volume che non sia quello di prova: \(volume.path)") }
let local = fm.temporaryDirectory.appendingPathComponent("QuadPane-fat32-\(UUID().uuidString)")
try fm.createDirectory(at: local, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: local) }

func contenuto(_ url: URL) -> Data? { try? Data(contentsOf: url) }
func nomi(_ url: URL) -> [String] { (try? fm.contentsOfDirectory(atPath: url.path)) ?? [] }
func scrivi(_ testo: String, in url: URL) throws { try Data(testo.utf8).write(to: url) }
func attendiConflitto(_ messaggio: String, _ operazione: () throws -> Void) {
    do { try operazione(); fatalError("FAIL: \(messaggio)") }
    catch let error as NSError {
        guard error.domain == "QuadPane", error.code == 3, error.localizedDescription.contains("Nessun file è stato sostituito.") else {
            fatalError("FAIL: \(messaggio): errore inatteso \(error)")
        }
        print("PASS: \(messaggio)")
    }
}
func identita(_ url: URL) -> String {
    guard let id = try? FileIdentity(url) else { return "illeggibile" }
    return "dev \(id.device) inode \(id.inode) nascita \(id.birthSeconds).\(id.birthNanoseconds)"
}

// Il volume deve essere davvero FAT32 e senza rinomina esclusiva: altrimenti la prova non vale
var info = statfs()
guard statfs(volume.path, &info) == 0 else { fatalError("statfs fallito") }
var tipoNome = info.f_fstypename
let tipo = withUnsafePointer(to: &tipoNome) { $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<CChar>.size * 16) { String(cString: $0) } }
assert(tipo == "msdos", "il volume di prova non è FAT: \(tipo)")
assert(!FileOperations.volumeSupportsExclusiveRenaming(at: volume))
print("PASS: il volume di prova è FAT (\(tipo)) e non supporta la rinomina esclusiva")

// Copia di un file con attributo esteso (come un file scaricato) e di una cartella
let origine = local.appendingPathComponent("file.txt")
try scrivi("contenuto", in: origine)
_ = "valore".withCString { setxattr(origine.path, "com.quadpane.prova", $0, strlen($0), 0, 0) }
try FileOperations.transfer(origine, to: volume, move: false)
let copiato = volume.appendingPathComponent("file.txt")
assert(contenuto(copiato) == Data("contenuto".utf8) && fm.fileExists(atPath: origine.path))
print("PASS: copia di un file nel volume")
let residui = nomi(volume).filter { $0.hasPrefix(".quadpane-") }
assert(residui.isEmpty, "residui: \(residui)")
print("PASS: nessuna cartella temporanea rimasta")
print("INFO: contenuto del volume dopo la copia di un file con attributo esteso: \(nomi(volume).sorted())")

let cartella = local.appendingPathComponent("Cartella")
try fm.createDirectory(at: cartella.appendingPathComponent("interna"), withIntermediateDirectories: true)
try scrivi("uno", in: cartella.appendingPathComponent("a.txt"))
try scrivi("due", in: cartella.appendingPathComponent("interna/b.txt"))
try FileOperations.transfer(cartella, to: volume, move: false)
assert(contenuto(volume.appendingPathComponent("Cartella/interna/b.txt")) == Data("due".utf8))
print("PASS: copia ricorsiva di una cartella nel volume")

// Conflitti: mai sovrascrivere, anche con nomi che differiscono solo per maiuscole (FAT non le distingue)
try scrivi("diverso", in: origine)
attendiConflitto("copia su un nome già presente rifiutata") { try FileOperations.transfer(origine, to: volume, move: false) }
assert(contenuto(copiato) == Data("contenuto".utf8))
print("PASS: il file esistente non è stato sovrascritto")
let maiuscolo = local.appendingPathComponent("FILE.TXT")
try scrivi("maiuscolo", in: maiuscolo)
attendiConflitto("copia con nome uguale a meno delle maiuscole rifiutata") { try FileOperations.transfer(maiuscolo, to: volume, move: false) }
assert(contenuto(copiato) == Data("contenuto".utf8))
let residuiConflitto = nomi(volume).filter { $0.hasPrefix(".quadpane-") }
assert(residuiConflitto.isEmpty, "residui: \(residuiConflitto)")
print("PASS: nessun residuo dopo i conflitti")

// Spostamento da un altro volume (copia e rimozione) e nello stesso volume (rinomina)
let daSpostare = local.appendingPathComponent("spostami.txt")
try scrivi("spostato", in: daSpostare)
try FileOperations.transfer(daSpostare, to: volume, move: true)
assert(!fm.fileExists(atPath: daSpostare.path) && contenuto(volume.appendingPathComponent("spostami.txt")) == Data("spostato".utf8))
print("PASS: spostamento dal Mac al volume")
let sottocartella = volume.appendingPathComponent("Cartella/interna")
try FileOperations.transfer(volume.appendingPathComponent("spostami.txt"), to: sottocartella, move: true)
assert(!fm.fileExists(atPath: volume.appendingPathComponent("spostami.txt").path) && contenuto(sottocartella.appendingPathComponent("spostami.txt")) == Data("spostato".utf8))
print("PASS: spostamento nello stesso volume")
try FileOperations.transfer(sottocartella.appendingPathComponent("spostami.txt"), to: local, move: true)
assert(contenuto(local.appendingPathComponent("spostami.txt")) == Data("spostato".utf8))
print("PASS: spostamento dal volume al Mac")

// Rinomina, conflitto e rinomina che cambia solo maiuscole e minuscole
let rinominato = try FileOperations.rename(copiato, name: "nuovo.txt")
assert(fm.fileExists(atPath: rinominato.path) && !fm.fileExists(atPath: copiato.path))
print("PASS: rinomina nel volume")
try scrivi("altro", in: volume.appendingPathComponent("occupato.txt"))
attendiConflitto("rinomina su un nome esistente rifiutata") { try FileOperations.rename(rinominato, name: "occupato.txt") }
assert(contenuto(rinominato) == Data("contenuto".utf8) && contenuto(volume.appendingPathComponent("occupato.txt")) == Data("altro".utf8))
print("PASS: i due file sono rimasti intatti")
attendiConflitto("rinomina su un nome uguale a meno delle maiuscole di un altro file rifiutata") { try FileOperations.rename(rinominato, name: "OCCUPATO.TXT") }
let soloMaiuscole = try FileOperations.rename(rinominato, name: "NUOVO.TXT")
assert(nomi(volume).contains("NUOVO.TXT") && !nomi(volume).contains("nuovo.txt"), "nomi: \(nomi(volume))")
assert(contenuto(soloMaiuscole) == Data("contenuto".utf8))
print("PASS: rinomina che cambia solo maiuscole e minuscole")
let cartellaMaiuscole = try FileOperations.rename(volume.appendingPathComponent("Cartella"), name: "CARTELLA")
assert(nomi(volume).contains("CARTELLA") && fm.fileExists(atPath: cartellaMaiuscole.appendingPathComponent("interna/b.txt").path))
print("PASS: rinomina di una cartella che cambia solo maiuscole e minuscole")

// Annullamento su FAT: l'identità (dispositivo, inode, data di creazione) resta valida?
let uno = volume.appendingPathComponent("identita.txt")
try scrivi("id", in: uno)
let id0 = try FileIdentity(uno)
print("INFO: identità alla creazione: \(identita(uno))")
Thread.sleep(forTimeInterval: 2)
for i in 1...5 { try scrivi("x", in: volume.appendingPathComponent("altro-\(i).txt")) }
sync()
let id1 = try FileIdentity(uno)
assert(id1 == id0, "l'identità è cambiata dopo altra attività nella cartella: \(identita(uno))")
print("PASS: l'identità resta stabile dopo altra attività nella cartella")
let due = try FileOperations.rename(uno, name: "identita-rinominato.txt")
print("INFO: identità dopo la rinomina: \(identita(due)) | uguale a prima: \(((try? FileIdentity(due)) == id0))")
// L'app registra l'annullamento DOPO l'operazione: l'identità catturata è quella del file già rinominato
let passo = try UndoStep(source: due, destination: uno)
for i in 6...8 { try scrivi("x", in: volume.appendingPathComponent("altro-\(i).txt")) }
sync()
try passo.validateIdentity()
_ = try passo.perform(control: TransferControl())
assert(fm.fileExists(atPath: uno.path) && !fm.fileExists(atPath: due.path))
print("PASS: annullamento di una rinomina sul volume")

let destinazioneInterna = cartellaMaiuscole.appendingPathComponent("interna")
let spostamento = try FileOperations.transfer(uno, to: destinazioneInterna, move: true)
print("INFO: identità dopo lo spostamento nello stesso volume: \(identita(destinazioneInterna.appendingPathComponent("identita.txt"))) | uguale a prima: \(((try? FileIdentity(destinazioneInterna.appendingPathComponent("identita.txt"))) == id0))")
guard let annullaSpostamento = spostamento.undo else { fatalError("FAIL: spostamento senza annullamento registrabile") }
sync()
try annullaSpostamento.validateIdentity()
_ = try annullaSpostamento.perform(control: TransferControl())
assert(fm.fileExists(atPath: uno.path) && !fm.fileExists(atPath: destinazioneInterna.appendingPathComponent("identita.txt").path))
print("PASS: annullamento di uno spostamento nello stesso volume")

let daMac = local.appendingPathComponent("da-mac.txt")
try scrivi("mac", in: daMac)
let dalMac = try FileOperations.transfer(daMac, to: volume, move: true)
guard let annullaDalMac = dalMac.undo else { fatalError("FAIL: spostamento dal Mac senza annullamento registrabile") }
sync()
try annullaDalMac.validateIdentity()
_ = try annullaDalMac.perform(control: TransferControl())
assert(contenuto(daMac) == Data("mac".utf8) && !fm.fileExists(atPath: volume.appendingPathComponent("da-mac.txt").path))
print("PASS: annullamento di uno spostamento dal Mac al volume (ritorno sul Mac)")
// L'annullamento di una copia sposta nel Cestino: non eseguito qui, scriverebbe nel Cestino reale.

// Nomi non validi su FAT: si vuole sapere che messaggio vede l'utente
let illegale = local.appendingPathComponent("a?b.txt")
try scrivi("x", in: illegale)
do { try FileOperations.transfer(illegale, to: volume, move: false); print("INFO: il nome con ? è stato accettato") }
catch { print("INFO: nome non valido su FAT, messaggio mostrato all'utente: \(error.localizedDescription)") }
let residuiFinali = nomi(volume).filter { $0.hasPrefix(".quadpane-") }
assert(residuiFinali.isEmpty, "residui: \(residuiFinali)")
print("PASS: nessuna cartella temporanea rimasta alla fine")
print("TUTTI I TEST FAT32 SUPERATI")
