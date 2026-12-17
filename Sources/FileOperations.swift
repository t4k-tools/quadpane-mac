import Foundation
import Darwin

enum FileOperations {
    struct Outcome { var warnings: [String] = []; var undo: UndoStep? }
    static func child(named name: String, in directory: URL) throws -> URL {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains(":"), !name.contains("\0") else {
            throw NSError(domain: "QuadPane", code: 1, userInfo: [NSLocalizedDescriptionKey: "Inserisci un nome valido, senza / o :."])
        }
        return directory.appendingPathComponent(name)
    }

    static func createFolder(named name: String, in directory: URL) throws -> URL {
        let url = try child(named: name, in: directory)
        guard mkdir(url.path, 0o777) == 0 else { throw posixError(errno, path: url.path) }
        return url
    }

    /// Vero se il volume che contiene la cartella supporta la rinomina esclusiva (`RENAME_EXCL`).
    /// Se la chiave non è leggibile il supporto è considerato assente.
    static func volumeSupportsExclusiveRenaming(at directory: URL) -> Bool {
        // L'URL risolto è sempre nuovo: non può portarsi dietro valori di risorsa in cache
        let url = directory.resolvingSymlinksInPath()
        return (try? url.resourceValues(forKeys: [.volumeSupportsExclusiveRenamingKey]))?.volumeSupportsExclusiveRenaming ?? false
    }

    /// Rinomina esclusiva di sistema: restituisce 0 oppure il codice errno. Sostituibile nei test per simulare ENOTSUP.
    static var exclusiveRename: (String, String) -> Int32 = { source, destination in
        renamex_np(source, destination, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
    }

    private static func conflictError(_ destination: URL) -> NSError {
        NSError(domain: "QuadPane", code: 3, userInfo: [NSLocalizedDescriptionKey: "Esiste già un elemento chiamato \(destination.lastPathComponent). Nessun file è stato sostituito."])
    }

    /// Unico punto in cui un elemento completo prende il nome definitivo: pubblicazione di una copia,
    /// spostamento nello stesso volume, rinomina e ripristino.
    /// Dove il volume lo supporta usa la rinomina esclusiva, atomica. Su FAT32/exFAT e simili (o se il
    /// sistema risponde ENOTSUP) fa come il Finder: controlla che il nome sia libero, poi rinomina.
    /// In questo secondo caso resta una finestra minima fra il controllo e la rinomina in cui un altro
    /// programma potrebbe creare lo stesso nome; non esiste una rinomina esclusiva su quei volumi.
    /// Qualsiasi altro errore, compreso EXDEV, viene propagato com'è.
    static func publish(_ source: URL, to destination: URL, volumeCheck: (URL) -> Bool = FileOperations.volumeSupportsExclusiveRenaming(at:)) throws {
        if volumeCheck(destination.deletingLastPathComponent()) {
            let code = exclusiveRename(source.path, destination.path)
            if code == 0 { return }
            if code == EEXIST { throw conflictError(destination) }
            guard code == ENOTSUP else { throw posixError(code, path: destination.path) }
        }
        var existing = stat()
        if lstat(destination.path, &existing) == 0 {
            // Unica eccezione: lo stesso elemento con un nome che cambia solo per maiuscole e minuscole
            var original = stat()
            guard lstat(source.path, &original) == 0 else { throw posixError(errno, path: source.path) }
            let sameItem = original.st_dev == existing.st_dev && original.st_ino == existing.st_ino
            let sameFolder = source.deletingLastPathComponent().resolvingSymlinksInPath() == destination.deletingLastPathComponent().resolvingSymlinksInPath()
            let onlyCase = source.lastPathComponent != destination.lastPathComponent &&
                source.lastPathComponent.caseInsensitiveCompare(destination.lastPathComponent) == .orderedSame
            guard sameItem && sameFolder && onlyCase else { throw conflictError(destination) }
        } else if errno != ENOENT {
            throw posixError(errno, path: destination.path)
        }
        guard Darwin.rename(source.path, destination.path) == 0 else { throw posixError(errno, path: destination.path) }
    }

    /// `volumeCheck` è sostituibile nei test per simulare un volume senza rinomina esclusiva.
    @discardableResult
    static func rename(_ source: URL, name: String, volumeCheck: (URL) -> Bool = FileOperations.volumeSupportsExclusiveRenaming(at:)) throws -> URL {
        let destination = try child(named: name, in: source.deletingLastPathComponent())
        if source == destination { return destination }
        try publish(source, to: destination, volumeCheck: volumeCheck)
        return destination
    }

    @discardableResult
    static func transfer(_ source: URL, to directory: URL, move: Bool, control: TransferControl = TransferControl(), destinationName: String? = nil, recordUndo: Bool = true, volumeCheck: (URL) -> Bool = FileOperations.volumeSupportsExclusiveRenaming(at:)) throws -> Outcome {
        try control.checkCancellation()
        let fm = FileManager.default
        let name = destinationName ?? source.lastPathComponent
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else { throw CocoaError(.fileWriteInvalidFileName) }
        let destination = directory.appendingPathComponent(name, isDirectory: false)
        var sourceInfo = stat()
        guard lstat(source.path, &sourceInfo) == 0 else { throw posixError(errno, path: source.path) }
        let isDirectory = (sourceInfo.st_mode & S_IFMT) == S_IFDIR
        let sourceLocation = source.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(source.lastPathComponent).standardizedFileURL.path
        let destinationLocation = directory.resolvingSymlinksInPath().appendingPathComponent(destination.lastPathComponent).standardizedFileURL.path
        let origin = source.resolvingSymlinksInPath().standardizedFileURL.path
        let target = directory.resolvingSymlinksInPath().standardizedFileURL.path
        if sourceLocation == destinationLocation ||
            (isDirectory && (target == origin || target.hasPrefix(origin == "/" ? "/" : origin + "/"))) {
            throw NSError(domain: "QuadPane", code: 2, userInfo: [NSLocalizedDescriptionKey: "La destinazione coincide con l'origine o si trova al suo interno."])
        }
        var destinationInfo = stat()
        if lstat(destination.path, &destinationInfo) == 0 {
            throw NSError(domain: "QuadPane", code: 3, userInfo: [NSLocalizedDescriptionKey: "Esiste già un elemento chiamato \(source.lastPathComponent). Nessun file è stato sostituito."])
        }
        guard errno == ENOENT else { throw posixError(errno, path: destination.path) }
        if move {
            // Lo spostamento nello stesso volume è una sola rinomina, senza cartelle spostate a metà.
            do {
                try publish(source, to: destination, volumeCheck: volumeCheck)
                return Outcome(undo: recordUndo ? try? UndoStep(source: destination, destination: source) : nil)
            } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EXDEV) {
                // Volume diverso: si copia per intero e poi si rimuove l'origine
            }
        }
        var outcome = try stagedCopy(source, to: destination, control: control, volumeCheck: volumeCheck)
        if move {
            // The complete destination is already published; finish this commit before honoring cancellation.
            do { try fm.removeItem(at: source) }
            catch { outcome.warnings.append("Copia completa in \(destination.path), ma l'origine non è stata rimossa completamente: \(error.localizedDescription)") }
        }
        if recordUndo && outcome.warnings.isEmpty { outcome.undo = try? UndoStep(source: destination, destination: move ? source : nil) }
        return outcome
    }

    /// Publish only a complete copy. The staging directory belongs exclusively to this operation.
    private static func stagedCopy(_ source: URL, to destination: URL, control: TransferControl, volumeCheck: (URL) -> Bool) throws -> Outcome {
        let fm = FileManager.default
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".quadpane-\(UUID().uuidString)")
        guard mkdir(staging.path, 0o700) == 0 else { throw posixError(errno, path: staging.path) }
        let payload = staging.appendingPathComponent("payload")
        do {
            try cancellableCopy(source, to: payload, control: control)
            try control.checkCancellation()
            // Con la rinomina esclusiva anche una destinazione creata durante la copia resta protetta
            try publish(payload, to: destination, volumeCheck: volumeCheck)
        } catch {
            do { try fm.removeItem(at: staging) }
            catch let cleanupError {
                throw NSError(domain: "QuadPane", code: 7, userInfo: [NSLocalizedDescriptionKey: "Operazione non completata: \(error.localizedDescription)\nImpossibile rimuovere i dati temporanei in \(staging.path): \(cleanupError.localizedDescription)"])
            }
            throw error
        }
        var outcome = Outcome()
        do { try fm.removeItem(at: staging) }
        catch {
            outcome.warnings.append("Copia completata in \(destination.path). Impossibile rimuovere la cartella temporanea vuota \(staging.path): \(error.localizedDescription)")
        }
        return outcome
    }

    private static func posixError(_ code: Int32, path: String) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: path])
    }

    private final class CopyContext {
        let control: TransferControl
        var error: Int32?
        init(_ control: TransferControl) { self.control = control }
    }

    private static let copyCallback: copyfile_callback_t = { what, stage, state, source, _, opaque in
        guard let opaque else { return COPYFILE_QUIT }
        let context = Unmanaged<CopyContext>.fromOpaque(opaque).takeUnretainedValue()
        if stage == COPYFILE_ERR { context.error = errno; return COPYFILE_QUIT }
        if context.control.isCancelled { return COPYFILE_QUIT }
        if what == COPYFILE_COPY_DATA || stage == COPYFILE_START {
            var bytes: off_t = 0
            if what == COPYFILE_COPY_DATA { _ = copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &bytes) }
            let name = source.map { URL(fileURLWithPath: String(cString: $0)).lastPathComponent } ?? ""
            context.control.report(file: name, bytes: Int64(bytes))
        }
        return COPYFILE_CONTINUE
    }

    private static func cancellableCopy(_ source: URL, to destination: URL, control: TransferControl) throws {
        try control.checkCancellation()
        guard let state = copyfile_state_alloc() else { throw posixError(ENOMEM, path: source.path) }
        defer { copyfile_state_free(state) }
        let context = CopyContext(control)
        let callback = unsafeBitCast(copyCallback, to: UnsafeRawPointer.self)
        guard copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), callback) == 0,
              copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(context).toOpaque()) == 0 else {
            throw posixError(errno, path: source.path)
        }
        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_EXCL | COPYFILE_NOFOLLOW)
        let result = withExtendedLifetime(context) { copyfile(source.path, destination.path, state, flags) }
        if result != 0 {
            let code = context.error ?? errno
            try control.checkCancellation()
            throw posixError(code, path: source.path)
        }
    }
}
