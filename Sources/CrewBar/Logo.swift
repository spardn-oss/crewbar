import AppKit
import SQLite3

/// The logo for whatever's in front, for the automatic pack: the app's own icon, or for
/// Chromium browsers the site's favicon from the browser's local cache. Read-only, no network.
enum Logo {
    /// Chromium browsers → their folder under ~/Library/Application Support.
    static let chromium: [String: String] = [
        "com.google.Chrome": "Google/Chrome", "com.microsoft.edgemac": "Microsoft Edge",
        "com.brave.Browser": "BraveSoftware/Brave-Browser", "company.thebrowser.Browser": "Arc/User Data",
    ]

    /// Host of the page in the front browser window, read from its address bar (Accessibility).
    static func browserHost(pid: pid_t) -> String? {
        func attr(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
        }
        guard let w = attr(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute) else { return nil }
        var queue = [w as! AXUIElement], seen = 0
        while !queue.isEmpty && seen < 400 {   // the toolbar comes early; don't walk the whole page
            let e = queue.removeFirst(); seen += 1
            if (attr(e, kAXRoleAttribute) as? String) == "AXTextField" {
                return host(of: attr(e, kAXValueAttribute) as? String ?? "")
            }
            if let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] { queue += kids }
        }
        return nil
    }

    /// "docs.google.com/x" or "https://notion.so" → host; plain search text → nil.
    static func host(of text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        let h = URL(string: t.contains("://") ? t : "https://" + t)?.host?.lowercased()
        return h?.contains(".") == true ? h : nil
    }

    /// "www.notion.so" → "Notion".
    static func siteName(_ host: String) -> String {
        let parts = host.split(separator: ".").filter { $0 != "www" }
        return (parts.first.map(String.init) ?? host).capitalized
    }

    /// The site's biggest cached favicon, from the most recently used browser profile.
    static func favicon(bundleID: String, host: String) -> NSImage? {
        guard let dir = chromium[bundleID] else { return nil }
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(dir)", isDirectory: true)
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? [])
            .map { base.appendingPathComponent($0).appendingPathComponent("Favicons") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        func modified(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        guard let file = files.max(by: { modified($0) < modified($1) }) else { return nil }
        var db: OpaquePointer?
        // immutable: the browser holds the file open; read a snapshot, never write or lock it.
        guard sqlite3_open_v2(file.absoluteString + "?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK
        else { sqlite3_close(db); return nil }
        defer { sqlite3_close(db) }
        let sql = """
            SELECT b.image_data FROM icon_mapping m JOIN favicon_bitmaps b ON b.icon_id = m.icon_id
            WHERE m.page_url >= ?1 AND m.page_url < ?2 ORDER BY b.width DESC LIMIT 1
            """
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for scheme in ["https", "http"] {
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(st) }
            sqlite3_bind_text(st, 1, "\(scheme)://\(host)/", -1, transient)
            sqlite3_bind_text(st, 2, "\(scheme)://\(host)0", -1, transient)   // "0" sorts right after "/": an index range
            if sqlite3_step(st) == SQLITE_ROW, let p = sqlite3_column_blob(st, 0) {
                let data = Data(bytes: p, count: Int(sqlite3_column_bytes(st, 0)))
                if let img = NSImage(data: data) { return img }
            }
        }
        return nil
    }

    /// The logo as a 10×10 pixel grid (nil = transparent) plus two colors for Mimi:
    /// the most common colorful pixel, and the next most common one.
    struct Pixels: Equatable { var cells: [[NSColor?]]; var body: NSColor; var stripe: NSColor }
    static let size = 10

    static func pixelate(_ image: NSImage) -> Pixels? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        var cells: [[NSColor?]] = []
        var counts: [Int: (n: Int, color: NSColor)] = [:]
        for y in 0..<size {
            var row: [NSColor?] = []
            for x in 0..<size {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { row.append(nil); continue }
                let solid = c.withAlphaComponent(1)
                row.append(solid)
                // Colorful pixels win; greys only count if there's nothing else.
                let grey = c.saturationComponent < 0.2
                let key = Int(c.redComponent * 5) * 100 + Int(c.greenComponent * 5) * 10 + Int(c.blueComponent * 5) + (grey ? 1000 : 0)
                counts[key, default: (0, solid)].n += grey ? 1 : 4
            }
            cells.append(row)
        }
        let ranked = counts.values.sorted { $0.n > $1.n }.map(\.color)
        guard var body = ranked.first else { return nil }
        if body.brightnessComponent < 0.35 { body = body.blended(withFraction: 0.45, of: .white) ?? body }   // visible on black
        let stripe = ranked.dropFirst().first ?? body.blended(withFraction: 0.4, of: .black) ?? body
        return Pixels(cells: cells, body: body, stripe: stripe)
    }
}
