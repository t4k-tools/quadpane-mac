import Foundation

final class PaneTab: Codable {
    var id = UUID()
    var directory: URL
    var history: [URL] = []
    var future: [URL] = []
    var filter = ""
    var selectedPaths: [String] = []
    var scrollY: Double = 0
    var thumbnails = false
    var thumbnailSize: Double = 88
    var searchOptions: SearchOptions?

    init(directory: URL) { self.directory = directory }
}

struct PaneSession: Codable {
    var tabs: [PaneTab]
    var selectedIndex: Int
}
