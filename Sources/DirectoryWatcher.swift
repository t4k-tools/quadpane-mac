import Foundation
import Darwin

final class DirectoryWatcher {
    let url: URL
    private let queue = DispatchQueue(label: "QuadPane.folderWatcher", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private let lock = NSLock()
    private var stopped = false

    init(url: URL, onReady: (() -> Void)? = nil, onChange: @escaping () -> Void) {
        self.url = url
        queue.async { [weak self] in
            guard let self else { return }
            let fd = open(url.resolvingSymlinksInPath().path, O_EVTONLY)
            guard fd >= 0 else { return }
            self.lock.lock()
            guard !self.stopped else { self.lock.unlock(); close(fd); return }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .attrib, .extend, .link, .revoke], queue: self.queue)
            source.setCancelHandler { close(fd) }
            source.setEventHandler { [weak self] in
                guard let self else { return }
                self.pending?.cancel()
                let item = DispatchWorkItem { DispatchQueue.main.async(execute: onChange) }
                self.pending = item; self.queue.asyncAfter(deadline: .now() + 0.35, execute: item)
            }
            self.source = source; source.resume(); self.lock.unlock()
            if let onReady { DispatchQueue.main.async(execute: onReady) }
        }
    }
    func stop() {
        lock.lock(); stopped = true; source?.cancel(); source = nil; lock.unlock()
    }
    deinit { stop() }
}
