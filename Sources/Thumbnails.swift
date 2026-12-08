import AppKit
import ImageIO

final class ThumbnailProvider {
    static let shared = ThumbnailProvider()
    private let cache = NSCache<NSString, NSImage>()
    private let queue = OperationQueue()
    private init() { cache.countLimit = 256; queue.maxConcurrentOperationCount = 3; queue.qualityOfService = .utility }
    @discardableResult
    func load(_ entry: Entry, pixels: Int, completion: @escaping (NSImage?) -> Void) -> Operation? {
        let key = "\(entry.url.path)|\(entry.modified?.timeIntervalSince1970 ?? 0)|\(pixels)" as NSString
        if let image = cache.object(forKey: key) { completion(image); return nil }
        guard !entry.directory else { completion(NSImage(named: NSImage.folderName)); return nil }
        let task = BlockOperation()
        task.addExecutionBlock { [weak self, weak task] in
            guard task?.isCancelled == false else { return }
            var image: NSImage?
            if let source = CGImageSourceCreateWithURL(entry.url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
               let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) {
                image = NSImage(cgImage: cg, size: .zero)
                if let image { self?.cache.setObject(image, forKey: key) }
            }
            let result = image
            DispatchQueue.main.async { if task?.isCancelled == false { completion(result) } }
        }
        queue.addOperation(task)
        return task
    }
}

private final class ThumbnailTile: NSView {
    var selected = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        if selected {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6).fill()
        }
    }
}

final class ThumbnailItem: NSCollectionViewItem {
    private var request = UUID()
    private var task: Operation?
    override func prepareForReuse() { super.prepareForReuse(); task?.cancel(); task = nil; request = UUID() }
    deinit { task?.cancel() }
    override func loadView() {
        view = ThumbnailTile()
        let image = NSImageView(); image.imageScaling = .scaleProportionallyUpOrDown
        let label = NSTextField(labelWithString: ""); label.font = .systemFont(ofSize: 11)
        label.alignment = .center; label.maximumNumberOfLines = 2; label.lineBreakMode = .byTruncatingMiddle
        imageView = image; textField = label
        for child in [image, label] { child.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(child) }
        NSLayoutConstraint.activate([
            image.topAnchor.constraint(equalTo: view.topAnchor, constant: 5), image.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 7), image.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -7),
            image.bottomAnchor.constraint(equalTo: label.topAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4), label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4), label.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4), label.heightAnchor.constraint(equalToConstant: 30)
        ])
    }
    override var isSelected: Bool { didSet { updateSelection() } }
    private func updateSelection() {
        (view as? ThumbnailTile)?.selected = isSelected
        textField?.textColor = isSelected ? .alternateSelectedControlTextColor : .labelColor
    }
    func configure(_ entry: Entry, size: CGFloat) {
        _ = view
        task?.cancel()
        request = UUID(); let id = request
        textField?.stringValue = entry.url.lastPathComponent; view.toolTip = entry.url.path
        imageView?.image = NSImage(systemSymbolName: entry.directory ? "folder.fill" : "doc", accessibilityDescription: nil)
        updateSelection()
        task = ThumbnailProvider.shared.load(entry, pixels: Int(size * 2)) { [weak self] image in
            guard let self, self.request == id, let image else { return }
            self.imageView?.image = image
        }
    }
}
