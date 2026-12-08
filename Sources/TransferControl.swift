import Foundation

/// Shared by the UI and the worker. Cancellation is cooperative, including copyfile data callbacks.
final class TransferControl: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var file = ""
    private var bytes: Int64 = 0
    private let onProgress: (@Sendable (TransferControl) -> Void)?

    init(onProgress: (@Sendable (TransferControl) -> Void)? = nil) { self.onProgress = onProgress }

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    func checkCancellation() throws { if isCancelled { throw CocoaError(.userCancelled) } }
    func report(file: String, bytes: Int64) {
        lock.lock(); self.file = file; self.bytes = bytes; lock.unlock()
        onProgress?(self)
    }
    var progress: (file: String, bytes: Int64) { lock.lock(); defer { lock.unlock() }; return (file, bytes) }
}
