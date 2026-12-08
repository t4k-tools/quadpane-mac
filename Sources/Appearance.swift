import AppKit

enum AppTheme: String {
    case dark, light

    var appearance: NSAppearance? { NSAppearance(named: self == .dark ? .darkAqua : .aqua) }
    var segment: Int { self == .dark ? 0 : 1 }

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

enum ThemeColors {
    static let chrome = NSColor(name: "QuadPane.chrome") { appearance in
        NSColor(white: AppTheme.isDark(appearance) ? 0.13 : 0.72, alpha: 1)
    }
    static let fileList = NSColor(name: "QuadPane.fileList") { appearance in
        NSColor(white: AppTheme.isDark(appearance) ? 0.12 : 0.92, alpha: 1)
    }
    static let secondaryText = NSColor(name: "QuadPane.secondaryText") { appearance in
        NSColor(white: AppTheme.isDark(appearance) ? 0.70 : 0.25, alpha: 1)
    }
    static let activeHeading = NSColor(name: "QuadPane.activeHeading") { appearance in
        AppTheme.isDark(appearance) ? .systemBlue : NSColor(srgbRed: 0.05, green: 0.22, blue: 0.46, alpha: 1)
    }
}

/// A painted background follows the app's appearance without storing a resolved layer color.
class ChromeView: NSView {
    override var isOpaque: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        ThemeColors.chrome.setFill()
        bounds.fill()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

final class FileCell: NSTableCellView {
    var secondary = false { didSet { updateTextColor() } }
    override var backgroundStyle: NSView.BackgroundStyle { didSet { updateTextColor() } }

    func updateTextColor() {
        textField?.textColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : (secondary ? ThemeColors.secondaryText : .labelColor)
    }
}
