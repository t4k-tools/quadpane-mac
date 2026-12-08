import Foundation

struct SearchOptions: Codable {
    var name = ""
    var extensions: [String] = []
    var minBytes: Int64?
    var maxBytes: Int64?
    var modifiedAfter: Date?
    var modifiedBefore: Date?

    func matches(_ entry: Entry) -> Bool {
        guard !entry.directory else { return false }
        if !name.isEmpty && !entry.url.lastPathComponent.localizedStandardContains(name) { return false }
        if !extensions.isEmpty && !extensions.contains(entry.url.pathExtension.lowercased()) { return false }
        if let minBytes, entry.size < minBytes { return false }
        if let maxBytes, entry.size > maxBytes { return false }
        if let modifiedAfter, (entry.modified ?? .distantPast) < modifiedAfter { return false }
        if let modifiedBefore, (entry.modified ?? .distantFuture) >= modifiedBefore { return false }
        return true
    }
}

struct SearchResults {
    var entries: [Entry]
    var unreadable: [String]
    var truncated: Bool
}

enum DirectorySearch {
    static func find(in root: URL, options: SearchOptions, showHidden: Bool, control: TransferControl, limit: Int = 10_000) throws -> SearchResults {
        try control.checkCancellation()
        let fm = FileManager.default
        let physical = root.resolvingSymlinksInPath()
        guard try physical.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw NSError(domain: "QuadPane", code: 20, userInfo: [NSLocalizedDescriptionKey: "La ricerca richiede una cartella."])
        }
        var unreadable: [String] = []
        var flags: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !showHidden { flags.insert(.skipsHiddenFiles) }
        guard let iterator = fm.enumerator(at: physical, includingPropertiesForKeys: Array(DirectoryContents.keys), options: flags, errorHandler: { url, _ in
            if unreadable.count < 20 { unreadable.append(url.path) }
            return !control.isCancelled
        }) else { throw CocoaError(.fileReadUnknown) }
        var found: [Entry] = []
        for case let url as URL in iterator {
            try control.checkCancellation()
            // Never descend into application staging areas or follow symlink directories.
            if url.lastPathComponent.hasPrefix(".quadpane-") { iterator.skipDescendants(); continue }
            let entry = DirectoryContents.entry(url, logicalURL: url)
            if options.matches(entry) {
                found.append(entry)
                if found.count >= limit { return SearchResults(entries: found, unreadable: unreadable, truncated: true) }
            }
        }
        try control.checkCancellation()
        return SearchResults(entries: found, unreadable: unreadable, truncated: false)
    }
}
