import AppKit

final class WorkspaceGrid: ChromeView {
    var mode = 4 { didSet { needsLayout = true } }
    var activeIndex = 0 { didSet { needsLayout = true } }
    var focused = false { didSet { needsLayout = true } }
    override var isFlipped: Bool { true }
    var visibleIndices: [Int] {
        if focused || mode == 1 { return [activeIndex] }
        if mode == 2 { let start = (activeIndex / 2) * 2; return [start, start + 1] }
        return [0, 1, 2, 3]
    }
    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); needsLayout = true }
    override func layout() {
        super.layout()
        let indices = visibleIndices
        for (i, view) in subviews.enumerated() {
            view.isHidden = !indices.contains(i)
            guard let position = indices.firstIndex(of: i) else { continue }
            let columns = indices.count == 1 ? 1 : 2
            let rows = indices.count == 4 ? 2 : 1
            let width = (bounds.width - CGFloat(columns - 1)) / CGFloat(columns)
            let height = (bounds.height - CGFloat(rows - 1)) / CGFloat(rows)
            view.frame = NSRect(x: CGFloat(position % columns) * (width + 1), y: CGFloat(position / columns) * (height + 1), width: width, height: height)
        }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        ThemeColors.secondaryText.withAlphaComponent(0.35).setFill()
        if visibleIndices.count > 1 { NSRect(x: (bounds.width - 1) / 2, y: 0, width: 1, height: bounds.height).fill() }
        if visibleIndices.count == 4 { NSRect(x: 0, y: (bounds.height - 1) / 2, width: bounds.width, height: 1).fill() }
    }
}
