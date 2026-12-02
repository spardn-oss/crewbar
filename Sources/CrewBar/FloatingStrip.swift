import AppKit

/// Macs without a Touch Bar: the same bar, floating above the Dock. SystemModalTouchBar hands
/// every bar and the Control Strip pet here instead of to the Touch Bar, so the views, moods and
/// taps (their mouse paths) are the Touch Bar's own; nothing is drawn twice.
/// It floats over every app and Space but never takes the keyboard; drag its background to move it.
enum FloatingStrip {
    /// config "strip": true or false; unset means on when this Mac has no Touch Bar.
    private(set) static var isOn = false

    static func setUp(_ wanted: Bool?) {
        isOn = wanted ?? !hasTouchBar()
    }

    private static func hasTouchBar() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-x", "TouchBarServer"]
        p.standardOutput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return true }   // can't tell: keep the old behaviour
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    private static weak var current: NSTouchBar?
    private static var barViews: [NSView] = []
    private static var trayView: NSView?
    private static let row: NSStackView = {
        let s = NSStackView()
        s.orientation = .horizontal
        s.spacing = 6
        s.alignment = .centerY
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }()
    private static var panel: NSPanel?
    /// The keyboard Esc still exists here, so the bar's own esc chip stays off the strip.
    private static let skipped: Set<String> = ["dev.crewbar.esc"]
    static let padding: CGFloat = 6

    static func show(_ bar: NSTouchBar) {
        current = bar
        barViews.forEach { $0.removeFromSuperview() }
        barViews = bar.defaultItemIdentifiers
            .filter { !skipped.contains($0.rawValue) }
            .compactMap { bar.delegate?.touchBar?(bar, makeItemForIdentifier: $0)?.view }
        layout()
    }

    static func hide(_ bar: NSTouchBar) {
        guard bar === current else { return }   // an older bar going away must not clear a newer one
        current = nil
        barViews.forEach { $0.removeFromSuperview() }
        barViews = []
        layout()
    }

    /// The Control Strip pet sits at the right end, like on the Touch Bar.
    static func setTray(_ view: NSView) {
        trayView = view
        layout()
    }

    /// The views on the strip now, left to right (for the self-test).
    static var shownViews: [NSView] { row.arrangedSubviews }

    private static func layout() {
        row.arrangedSubviews.forEach { row.removeArrangedSubview($0) }
        for v in barViews + [trayView].compactMap({ $0 }) { row.addArrangedSubview(v) }
        let p = panel ?? makePanel()
        let size = row.fittingSize
        guard size.width > 0 else { p.orderOut(nil); return }
        let w = size.width + padding * 2, h = max(size.height, 30) + padding * 2
        let screen = (p.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        // Keep the strip's centre where it is (or where the person dragged it); first time,
        // centred just above the Dock.
        let midX = p.isVisible ? p.frame.midX : screen.midX
        let y = p.isVisible ? p.frame.minY : screen.minY + 8
        p.setFrame(NSRect(x: midX - w / 2, y: y, width: w, height: h), display: true)
        p.orderFrontRegardless()
    }

    private static func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.appearance = NSAppearance(named: .darkAqua)   // labels read as they do on the Touch Bar
        let bg = NSView()
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor(srgbRed: 0.043, green: 0.051, blue: 0.078, alpha: 1).cgColor
        bg.layer?.cornerRadius = 10
        bg.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: padding),
            row.centerYAnchor.constraint(equalTo: bg.centerYAnchor),
        ])
        p.contentView = bg
        panel = p
        return p
    }
}
