import AppKit

/// Presents an NSTouchBar on top of whatever app is frontmost, and puts a
/// small item in the Control Strip (the always-visible right end of the bar).
///
/// Honesty corner: the NSTouchBar API itself is official AppKit, but Apple
/// never shipped a public way for a *background* app to put content on the
/// Touch Bar. Every Touch Bar customizer (Pock, MTMR, …) uses these same
/// AppKit class methods and DFRFoundation functions, stable since macOS 10.14.
/// We look them up at runtime and quietly do nothing if a future macOS
/// removes them — CrewBar degrades, it never crashes.
enum SystemModalTouchBar {
    private static let presentSelector =
        NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
    private static let dismissSelector =
        NSSelectorFromString("dismissSystemModalTouchBar:")
    private static let addTraySelector = NSSelectorFromString("addSystemTrayItem:")

    static var isSupported: Bool {
        (NSTouchBar.self as AnyObject).responds(to: presentSelector)
    }

    /// `trayItem`: the Control Strip item this bar belongs to, so closing it
    /// tucks it back into that item.
    static func present(_ bar: NSTouchBar, trayItem: NSTouchBarItem.Identifier? = nil) {
        if FloatingStrip.isOn { FloatingStrip.show(bar); return }
        guard isSupported else { return }
        _ = (NSTouchBar.self as AnyObject).perform(presentSelector, with: bar, with: trayItem?.rawValue)
    }

    static func dismiss(_ bar: NSTouchBar) {
        if FloatingStrip.isOn { FloatingStrip.hide(bar); return }
        guard (NSTouchBar.self as AnyObject).responds(to: dismissSelector) else { return }
        _ = (NSTouchBar.self as AnyObject).perform(dismissSelector, with: bar)
    }

    // MARK: - Control Strip

    private typealias PresenceFn = @convention(c) (CFString, Bool) -> Void
    private static let dfr = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY)

    private static func symbol<T>(_ name: String, as: T.Type) -> T? {
        guard let dfr = dfr, let sym = dlsym(dfr, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    static var controlStripSupported: Bool {
        (NSTouchBarItem.self as AnyObject).responds(to: addTraySelector)
            && symbol("DFRElementSetControlStripPresenceForIdentifier", as: PresenceFn.self) != nil
    }

    /// Adds `item` to the Control Strip, visible in every app.
    @discardableResult
    static func addToControlStrip(_ item: NSTouchBarItem) -> Bool {
        if FloatingStrip.isOn {
            guard let view = item.view else { return false }
            FloatingStrip.setTray(view)
            return true
        }
        guard controlStripSupported,
              let setPresence = symbol("DFRElementSetControlStripPresenceForIdentifier", as: PresenceFn.self)
        else { return false }
        _ = (NSTouchBarItem.self as AnyObject).perform(addTraySelector, with: item)
        setPresence(item.identifier.rawValue as CFString, true)
        return true
    }
}
