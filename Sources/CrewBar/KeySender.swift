import AppKit
import ApplicationServices

/// Sends keystrokes to whatever app is frontmost. This is how Touch Bar
/// buttons answer Claude's prompts and run app shortcuts — macOS requires
/// the one-time Accessibility permission for it.
enum KeySender {
    static let escape: CGKeyCode = 53
    static let returnKey: CGKeyCode = 36

    /// Ask macOS for Accessibility access, showing the system prompt the
    /// first time. Returns whether we currently have it.
    @discardableResult
    static func ensureTrusted() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func tap(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }

    /// Type arbitrary text using unicode key events, optionally pressing
    /// Return afterwards. Works regardless of keyboard layout.
    static func type(_ text: String, pressReturn: Bool = false) {
        let source = CGEventSource(stateID: .hidSystemState)
        // CGEvent caps the unicode payload, so send in small chunks.
        for chunk in text.chunked(into: 16) {
            let chars = Array(chunk.utf16)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                e?.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
                e?.post(tap: .cghidEventTap)
            }
        }
        if pressReturn { tap(returnKey) }
    }

    // MARK: - Shortcuts

    /// Presses a shortcut written like "cmd+shift+t", "left", "space", "ctrl+;".
    /// Returns false if it doesn't parse (nothing is sent).
    @discardableResult
    static func press(_ combo: String) -> Bool {
        guard let (code, flags) = parse(combo) else { return false }
        tap(code, flags: flags)
        return true
    }

    static func parse(_ combo: String) -> (CGKeyCode, CGEventFlags)? {
        var flags: CGEventFlags = []
        var key: CGKeyCode?
        for part in combo.lowercased().split(separator: "+").map(String.init) {
            switch part {
            case "cmd": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "opt", "alt": flags.insert(.maskAlternate)
            case "ctrl": flags.insert(.maskControl)
            default:
                guard key == nil, let k = keyCodes[part] else { return nil }
                key = k
            }
        }
        return key.map { ($0, flags) }
    }

    /// US-layout virtual key codes (Carbon kVK_*), enough for the built-in packs.
    private static let keyCodes: [String: CGKeyCode] = {
        var m: [String: CGKeyCode] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
            "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
            "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
            "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
            "tab": 48, "space": 49, "`": 50, "delete": 51, "esc": 53, "return": 36,
            "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
            "f9": 101, "f10": 109, "f11": 103, "f12": 111, "pageup": 116, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126,
        ]
        m["enter"] = 36
        return m
    }()

    // MARK: - Media keys

    enum MediaKey: Int32 {
        case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7, playPause = 16, next = 17, previous = 18
    }

    /// Presses a hardware media key. macOS routes it to whatever is playing
    /// (including a Netflix / YouTube / Prime tab in the browser).
    static func media(_ key: MediaKey) {
        for down in [true, false] {
            let data1 = Int((key.rawValue << 16) | ((down ? 0xa : 0xb) << 8))
            let e = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                       modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00),
                                       timestamp: 0, windowNumber: 0, context: nil,
                                       subtype: 8, data1: data1, data2: -1)
            e?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

private extension String {
    func chunked(into size: Int) -> [String] {
        var result: [String] = []
        var index = startIndex
        while index < endIndex {
            let end = self.index(index, offsetBy: size, limitedBy: endIndex) ?? endIndex
            result.append(String(self[index..<end]))
            index = end
        }
        return result
    }
}
