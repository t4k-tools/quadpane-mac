import Foundation
import Darwin

struct FileIdentity: Equatable {
    let device: Int32
    let inode: UInt64
    let birthSeconds: Int
    let birthNanoseconds: Int

    init(_ url: URL) throws {
        var value = stat()
        guard lstat(url.path, &value) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path]) }
        device = value.st_dev; inode = value.st_ino
        birthSeconds = value.st_birthtimespec.tv_sec; birthNanoseconds = value.st_birthtimespec.tv_nsec
    }
}

struct UndoStep {
    let source: URL
    /// nil means a created copy or folder is moved to the Trash, never permanently deleted.
    let destination: URL?
    let identity: FileIdentity

    init(source: URL, destination: URL?) throws {
        self.source = source; self.destination = destination; identity = try FileIdentity(source)
    }

    func validateIdentity() throws {
        guard try FileIdentity(source) == identity else {
            throw NSError(domain: "QuadPane", code: 21, userInfo: [NSLocalizedDescriptionKey: "L'elemento in \(source.path) è stato sostituito. Annullamento interrotto per conservarlo."])
        }
    }

    func perform(control: TransferControl) throws -> FileOperations.Outcome {
        try control.checkCancellation(); try validateIdentity()
        if let destination {
            if source.deletingLastPathComponent().resolvingSymlinksInPath() == destination.deletingLastPathComponent().resolvingSymlinksInPath() {
                try FileOperations.renameExclusively(source, to: destination)
                return FileOperations.Outcome()
            }
            return try FileOperations.transfer(source, to: destination.deletingLastPathComponent(), move: true, control: control, destinationName: destination.lastPathComponent, recordUndo: false)
        }
        try FileManager.default.trashItem(at: source, resultingItemURL: nil)
        return FileOperations.Outcome()
    }
}

struct UndoBatch {
    var label: String
    var steps: [UndoStep]
}
