import Foundation

struct Entry: Equatable {
    let url: URL
    let directory: Bool
    let size: Int64
    let modified: Date?
    /// Descrizione localizzata del tipo di file (es. «Documento PDF»), come nel Finder.
    var kind: String = ""
}

enum DirectoryContents {
    static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey]
    static func entry(_ url: URL, logicalURL: URL) -> Entry {
        let values = try? url.resourceValues(forKeys: keys)
        let target = values?.isSymbolicLink == true ? try? url.resolvingSymlinksInPath().resourceValues(forKeys: keys) : values
        return Entry(url: logicalURL, directory: target?.isDirectory == true && target?.isPackage != true, size: Int64(values?.fileSize ?? 0), modified: values?.contentModificationDate, kind: target?.localizedTypeDescription ?? values?.localizedTypeDescription ?? "")
    }
    static func filtered(_ entries: [Entry], query: String, sortKey: String?, ascending: Bool) -> [Entry] {
        entries.filter { query.isEmpty || $0.url.lastPathComponent.localizedStandardContains(query) }.sorted { a, b in
            if a.directory != b.directory { return a.directory }
            switch sortKey {
            case "size" where a.size != b.size: return ascending ? a.size < b.size : a.size > b.size
            case "kind":
                // Le cartelle restano sempre in testa; fra i file si raggruppa per tipo, poi per nome.
                let order = a.kind.localizedStandardCompare(b.kind)
                if order != .orderedSame { return ascending ? order == .orderedAscending : order == .orderedDescending }
                let byName = a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent)
                return ascending ? byName == .orderedAscending : byName == .orderedDescending
            case "date":
                let first = a.modified ?? .distantPast, second = b.modified ?? .distantPast
                if first != second { return ascending ? first < second : first > second }
                fallthrough
            default:
                let order = a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent)
                return ascending ? order == .orderedAscending : order == .orderedDescending
            }
        }
    }

    static func selectionIndexes(in entries: [Entry], selected: Set<URL>) -> IndexSet {
        let paths = Set(selected.map { $0.standardizedFileURL.path })
        return IndexSet(entries.indices.filter { paths.contains(entries[$0].url.standardizedFileURL.path) })
    }

    static func read(_ directory: URL, showHidden: Bool) throws -> [Entry] {
        let physicalDirectory = directory.resolvingSymlinksInPath()
        let values = try physicalDirectory.resourceValues(forKeys: [.isDirectoryKey])
        guard values.isDirectory == true else {
            throw NSError(domain: "QuadPane", code: 4, userInfo: [NSLocalizedDescriptionKey: "Il percorso non è una cartella."])
        }
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        return try FileManager.default.contentsOfDirectory(at: physicalDirectory, includingPropertiesForKeys: Array(keys), options: options).map { url in
            // Retain the logical path shown in the pane (e.g. /var rather than /private/var).
            let logicalURL = directory.appendingPathComponent(url.lastPathComponent, isDirectory: false)
            return entry(url, logicalURL: logicalURL)
        }
    }
}
