import AppKit

/// Watches the red badge numbers on Dock icons (WhatsApp 5, Mail 2…) through Accessibility.
/// It reads only which app and how many: never who wrote or what. Polls every 5 s, off the
/// main thread, with a 1 s timeout so a busy Dock can't stall CrewBar.
final class DockBadges {
    struct Rise: Equatable { let bundleID: String; let name: String; let added: Int; let dot: Bool }
    var onRise: ((Rise) -> Void)?
    private var timer: Timer?
    private let queue = DispatchQueue(label: "dev.crewbar.dock", qos: .utility)
    /// Per app: the highest count seen since you last opened it. Only going above that counts,
    /// so a badge that dips and comes back after a phone sync doesn't fire again.
    private var high: [String: Int] = [:]
    private var started = false

    func start() {
        guard timer == nil else { return }
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.poll() }
    }

    func stop() { timer?.invalidate(); timer = nil }

    /// You opened the app: what's there now is seen.
    func seen(_ bundleID: String) { queue.async { self.high[bundleID] = nil; self.reset.insert(bundleID) } }
    private var reset = Set<String>()

    /// "5" → 5, "•" (a dot, no number) → 1, "" → 0.
    static func count(_ label: String) -> (n: Int, dot: Bool) {
        let t = label.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return (0, false) }
        if let n = Int(t.filter(\.isNumber)), t.contains(where: \.isNumber) { return (n, false) }
        return (1, true)
    }

    private var inFlight = false                 // main thread only: a hung Dock can't pile up checks

    private func poll() {
        guard !inFlight else { return }
        inFlight = true
        queue.async { [weak self] in
            guard let self = self else { return }
            defer { DispatchQueue.main.async { self.inFlight = false } }
            let now = Self.read()
            let resets = self.reset; self.reset.removeAll()          // apps you opened since the last look
            var rises: [Rise] = []
            for (id, v) in now {
                let before = self.high[id]
                if resets.contains(id) || (!self.started && before == nil) { self.high[id] = v.n; continue }
                if v.n > (before ?? 0) {
                    rises.append(Rise(bundleID: id, name: v.name, added: v.n - (before ?? 0), dot: v.dot))
                    self.high[id] = v.n
                }
            }
            for id in self.high.keys where now[id] == nil { self.high[id] = 0 }      // badge cleared
            self.started = true
            guard !rises.isEmpty else { return }
            DispatchQueue.main.async { rises.forEach { self.onRise?($0) } }
        }
    }

    /// Bundle id → (name, count) for every Dock item showing a badge.
    static func read() -> [String: (name: String, n: Int, dot: Bool)] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 1.0)
        func attr(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
        }
        var out: [String: (String, Int, Bool)] = [:]
        for list in (attr(app, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
            for item in (attr(list, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
                guard let label = attr(item, "AXStatusLabel") as? String,
                      let url = (attr(item, kAXURLAttribute) as? NSURL) as URL?,
                      let id = Bundle(url: url)?.bundleIdentifier else { continue }
                let c = count(label)
                if c.n > 0 { out[id] = (attr(item, kAXTitleAttribute) as? String ?? id, c.n, c.dot) }
            }
        }
        return out
    }
}

/// A messenger brings the news over whatever bar is showing: arrives, greets the character
/// there like a friend, takes over the bar (the app's own icon, the count, Open / Later), then
/// waves and goes. One at a time; more news for the same app joins the card already showing.
final class MessengerView: NSView {
    struct News {
        var bundleID: String; var name: String; var added: Int; var dot: Bool
        var big: String? = nil    // shown instead of the count (a meeting: "4 min")
        var line: String? = nil   // shown instead of "new messages"
        var link: URL? = nil      // Open goes here instead of the app (a meeting's join link)
    }
    /// Who's on the bar right now, to greet ("Clawd", "Benny"…).
    var partner: () -> String = { "Clawd" }
    /// False while you're typing, a prompt is up, or a focus session runs: news waits.
    var mayShow: () -> Bool = { true }
    var onOpen: ((News) -> Void)?

    private var queue: [News] = []
    private var cur: (news: News, at: CFTimeInterval, end: CFTimeInterval?, opened: Bool, bump: CFTimeInterval)?
    private var lastShown: [String: CFTimeInterval] = [:]
    private var timer: Timer?
    private var sparks: [(x: CGFloat, y: CGFloat, life: CGFloat)] = []
    static let cooldown: CFTimeInterval = 120          // one arrival per app every 2 min; more merges in
    static let takeoverEnd: CGFloat = 8.6

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { taking ? super.hitTest(point) : nil }
    override init(frame: NSRect) { super.init(frame: frame); allowedTouchTypes = [.direct] }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { timer?.invalidate() }

    func deliver(_ n: News) {
        let now = CACurrentMediaTime()
        if n.big != nil { queue.append(n); run(); return }   // a meeting is its own card, never merged into another
        if let c = cur, c.news.bundleID == n.bundleID, c.end == nil, q < endQ {   // joins the card on screen
            cur?.news.added += n.added; cur?.bump = now; return
        }
        if let i = queue.firstIndex(where: { $0.bundleID == n.bundleID }) { queue[i].added += n.added; return }
        if let last = lastShown[n.bundleID], now - last < Self.cooldown {      // too soon: wait, merged
            queue.append(n); run(); return
        }
        queue.append(n); run()
    }

    private func run() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private var q: CGFloat { cur.map { CGFloat(CACurrentMediaTime() - $0.at) } ?? 99 }
    private var endQ: CGFloat { cur.flatMap { c in c.end.map { CGFloat($0 - c.at) } } ?? Self.takeoverEnd }
    private var taking: Bool { cur != nil && q > 3.2 && q < endQ }

    private func tick() {
        let now = CACurrentMediaTime()
        if cur == nil {
            let ready = queue.firstIndex { n in lastShown[n.bundleID].map { now - $0 >= Self.cooldown } ?? true }
            if let i = ready, mayShow(), window != nil, !isHiddenOrHasHiddenAncestor {
                cur = (queue.remove(at: i), now, nil, false, 0)
                lastShown[cur!.news.bundleID] = now
            } else if queue.isEmpty {
                timer?.invalidate(); timer = nil; needsDisplay = true; return
            } else {                                                           // waiting: sleep, look again in 1 s
                timer?.invalidate(); timer = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.run() }
                return
            }
        }
        if q > endQ + 1.6 { cur = nil }
        sparks = sparks.compactMap { s in s.life > 0.03 ? (s.x, s.y, s.life - 0.03) : nil }
        if taking, Int.random(in: 0..<3) == 0 { sparks.append((.random(in: 0...bounds.width), .random(in: 0...26), 0.6)) }
        needsDisplay = true
    }

    override func touchesBegan(with event: NSEvent) { TouchGate.saw(event) }
    override func touchesMoved(with event: NSEvent) { TouchGate.saw(event) }
    override func touchesEnded(with event: NSEvent) {
        guard !TouchGate.blocked(event) else { return }   // a volume swipe over the card never taps Open
        if let p = event.touches(matching: .ended, in: self).first?.location(in: self) { tapped(p) }
    }
    override func mouseUp(with event: NSEvent) { tapped(convert(event.locationInWindow, from: nil)) }

    private func tapped(_ p: NSPoint) {
        guard taking, let c = cur else { return }
        if openRect.contains(p) { cur?.opened = true; onOpen?(c.news) }
        if openRect.contains(p) || laterRect.contains(p) { cur?.end = CACurrentMediaTime() }
    }

    private var openRect: NSRect { NSRect(x: bounds.width - 162, y: 4, width: 76, height: 22) }
    private var laterRect: NSRect { NSRect(x: bounds.width - 80, y: 4, width: 76, height: 22) }

    // MARK: Who brings what

    enum Messenger { case kiki, pip, bao, mochi, plane, mimi, hoot, bolt }
    static func messenger(_ id: String) -> Messenger {
        switch id {
        case "net.whatsapp.WhatsApp", "desktop.WhatsApp": return .kiki
        case "com.microsoft.Outlook", "com.apple.mail": return .pip
        case "com.microsoft.teams2", "com.microsoft.teams": return .bao
        case "com.apple.MobileSMS": return .mochi
        case "ru.keepcoder.Telegram", "org.telegram.desktop": return .plane
        case "com.apple.iCal": return .pip   // Pip brings your next meeting
        case "com.hnc.Discord": return .bolt
        default: return .mimi
        }
    }
    static func sprite(_ m: Messenger) -> Sprite? {
        switch m {
        case .kiki: return Cast.kiki
        case .pip: return Cast.pip
        case .bao: return Cast.bao
        case .mochi: return Cast.mochi
        case .hoot: return Cast.hoot
        case .bolt: return Cast.bolt
        case .mimi: return Cast.mimi
        case .plane: return nil
        }
    }
    static func name(_ m: Messenger) -> String {
        switch m {
        case .kiki: return "Kiki"
        case .pip: return "Pip"
        case .bao: return "Bao"
        case .mochi: return "Mochi"
        case .hoot: return "Benny"
        case .bolt: return "Zip"
        case .mimi: return "Mimi"
        case .plane: return "the plane"
        }
    }
    private var iconCache: [String: (NSImage, NSColor)] = [:]
    private func icon(_ id: String) -> (NSImage, NSColor)? {
        if let c = iconCache[id] { return c }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        let col = Logo.pixelate(img)?.body ?? NSColor(srgbRed: 0.4, green: 0.7, blue: 1, alpha: 1)
        iconCache[id] = (img, col)
        return (img, col)
    }

    // MARK: Drawing

    private func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); r.fill() }

    @discardableResult
    private func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ c: NSColor, bold: Bool = false) -> CGFloat {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: bold ? .bold : .medium), .foregroundColor: c])
        a.draw(at: NSPoint(x: x, y: y))
        return a.size().width
    }

    private func bubble(_ s: String, x: CGFloat) {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 8, weight: .semibold), .foregroundColor: NSColor(white: 0.07, alpha: 1)])
        let w = a.size().width + 8, bx = max(1, min(bounds.width - w - 1, x))
        NSColor(white: 0.96, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: bx, y: 0, width: w, height: 11), xRadius: 3, yRadius: 3).fill()
        a.draw(at: NSPoint(x: bx + 4, y: 0.5))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = cur else { return }
        let n = c.news, m = Self.messenger(n.bundleID), (img, col) = icon(n.bundleID) ?? (NSImage(), NSColor.systemBlue)
        let t = CGFloat(CACurrentMediaTime()), q = self.q, end = endQ, w = bounds.width
        let flies = m == .kiki || m == .pip || m == .plane
        let take = max(0, min(1, (q - 3.2) / 0.45)) * (q < end ? 1 : max(0, 1 - (q - end) / 0.45))
        let minimal = ClawdView.minimal
        // 1-2. Arrive, then greet the friend on the bar (they sit just left of this row).
        let greetX: CGFloat = 6
        var mx = greetX, my: CGFloat = 13
        if q < 1.3 { let e = 1 - pow(1 - q / 1.3, 3); mx = w + 20 - (w + 20 - greetX) * e; my = flies ? 2 + e * 11 : 13 }
        if q > end + 0.2 { let l = q - end - 0.2; mx = greetX + l * 380; my = flies ? 13 - l * 40 : 13 }
        if take < 1 && !minimal {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(1 - take)
            NSColor(white: 0, alpha: 0.55).setFill(); NSRect(x: mx - 4, y: 0, width: 40, height: bounds.height).fill()
            drawMessenger(m, x: mx, y: my, flip: q < end + 0.2, t: t, wings: flies && (q < 1.3 || q > end + 0.2))
            if q > 1.3 && q < 3.2 {
                if q > 1.85 && q < 2.1 {                                   // the high five
                    for k in 0..<6 { let a = CGFloat(k) * 1.05, r = (q - 1.85) * 30
                        fill(NSRect(x: 2 + cos(a) * r, y: 14 + sin(a) * r * 0.6, width: 1.6, height: 1.6), k % 2 == 0 ? NSColor(srgbRed: 1, green: 0.82, blue: 0.4, alpha: 1) : .white) }
                }
                if q < 2.4 { bubble(m == .plane ? "Delivery!" : "Hey \(partner())!", x: mx - 2) }
                else { bubble(m == .plane ? "A plane!" : "Hi \(Self.name(m))!", x: 0) }
            }
            if q > end + 0.2 && q < end + 1.1 { bubble(c.opened ? "Opening it!" : "Bye!", x: mx - 4) }
            NSGraphicsContext.restoreGraphicsState()
        }
        // 3. The takeover: the app's colour, its icon, the count, the messenger performing.
        guard take > 0 || minimal && q < end else { return }
        let a = minimal ? 1 : take
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(a)
        fill(bounds, (col.blended(withFraction: 0.78, of: .black) ?? .black))
        let sweep = ((q - 3.2) * 160).truncatingRemainder(dividingBy: w + 200) - 100
        if !minimal, let g = NSGradient(colors: [NSColor(white: 1, alpha: 0), NSColor(white: 1, alpha: 0.12), NSColor(white: 1, alpha: 0)]) {
            g.draw(in: NSRect(x: sweep - 60, y: 0, width: 120, height: bounds.height), angle: 0)
        }
        fill(NSRect(x: 0, y: bounds.height - 1, width: w, height: 1), col)
        if !minimal { drawPerformer(m, x: 6, t: t, q: q, col: col) }
        let pop = minimal ? 1 : min(1, max(0, (q - 3.4) * 3)), s = 22 * (0.6 + 0.4 * (1 - pow(1 - pop, 3)))
        let lx: CGFloat = 76
        if !minimal && q > 3.4 && q < 4 {
            let r = (q - 3.4) * 40, ring = NSBezierPath(ovalIn: NSRect(x: lx + 11 - r, y: 15 - r, width: r * 2, height: r * 2))
            ring.lineWidth = 1.2; col.withAlphaComponent(1 - (q - 3.4) / 0.6).setStroke(); ring.stroke()
        }
        img.draw(in: NSRect(x: lx + 11 - s / 2, y: 15 - s / 2, width: s, height: s), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let shown = n.dot ? 0 : (minimal ? n.added : min(n.added, Int(max(0, q - 3.6) * 4) + (q > 3.6 ? 1 : 0)))
        let bump = CACurrentMediaTime() - c.bump < 0.4 ? -sin(CGFloat(CACurrentMediaTime() - c.bump) / 0.4 * .pi) * 3 : 0
        let big = n.big ?? (n.dot ? "•" : "\(shown)")
        let bw = text(big, lx + 26, (n.dot && n.big == nil ? 2 : 3) + bump, n.big == nil ? 18 : 14, .white, bold: true)
        let nx = lx + 30 + bw
        text(n.name, nx, 3, 9.5, .white, bold: true)
        text(n.line ?? (n.dot ? "new activity" : n.added == 1 ? "new message" : "new messages"), nx, 15, 8, NSColor(white: 1, alpha: 0.75))
        let glow = 0.5 + 0.5 * sin(t * 5)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowColor = col; sh.shadowBlurRadius = minimal ? 0 : 6 * glow; sh.set()
        col.setFill(); NSBezierPath(roundedRect: openRect, xRadius: 5, yRadius: 5).fill()
        NSGraphicsContext.restoreGraphicsState()
        text("Open", openRect.minX + 23, 9, 9.5, .white, bold: true)
        NSColor(white: 1, alpha: 0.12).setFill(); NSBezierPath(roundedRect: laterRect, xRadius: 5, yRadius: 5).fill()
        text("Later", laterRect.minX + 23, 9, 9.5, NSColor(white: 0.85, alpha: 1))
        let left = max(0, 1 - (q - 3.6) / (end - 3.6))
        fill(NSRect(x: openRect.minX, y: 27.5, width: (laterRect.maxX - openRect.minX) * left, height: 1), col)
        for sp in sparks { fill(NSRect(x: sp.x, y: sp.y, width: 1, height: 1), NSColor(white: 1, alpha: sp.life * 1.5)) }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawMessenger(_ m: Messenger, x: CGFloat, y: CGFloat, flip: Bool, t: CGFloat, wings: Bool) {
        if m == .plane {
            let p = NSBezierPath()
            p.move(to: NSPoint(x: x, y: y + 2)); p.line(to: NSPoint(x: x + 22, y: y + 6)); p.line(to: NSPoint(x: x, y: y + 10)); p.line(to: NSPoint(x: x + 5, y: y + 6)); p.close()
            NSColor.white.setFill(); p.fill()
            return
        }
        guard let s = Self.sprite(m) else { return }
        Cast.paint(s, x: x, top: y, px: 2, flip: flip)
        if wings { fill(NSRect(x: x + 3, y: y + 9 + (Int(t * 12) % 2 == 0 ? 0 : 3), width: 11, height: 2), .white) }
    }

    /// Each messenger's act during the takeover.
    private func drawPerformer(_ m: Messenger, x: CGFloat, t: CGFloat, q: CGFloat, col: NSColor) {
        switch m {
        case .kiki:                                                    // dances, phone buzzing
            let y = 12 - abs(sin(q * 6)) * 4
            Cast.paint(Cast.kiki, x: x + sin(q * 3) * 3, top: y, px: 2, flip: true)
            fill(NSRect(x: x + 28, y: y + 3 + sin(q * 20) * 0.8, width: 6, height: 10), NSColor(white: 0.13, alpha: 1))
            fill(NSRect(x: x + 29, y: y + 4, width: 4, height: 7), col)
        case .pip:                                                     // opens the envelope, letter rises
            Cast.paint(Cast.pip, x: x, top: 12, px: 2, flip: true)
            let o = min(1, max(0, (q - 3.5) * 2))
            fill(NSRect(x: x + 28, y: 18, width: 13, height: 9), NSColor(white: 0.96, alpha: 1))
            if o > 0 { fill(NSRect(x: x + 30, y: 18 - o * 9, width: 9, height: 8), NSColor(srgbRed: 1, green: 0.98, blue: 0.9, alpha: 1)) }
        case .bao:                                                     // spins on his chair, notes circle
            Cast.paint(Cast.bao, x: x, top: 10, px: 2, flip: sin(q * 9) > 0)
            fill(NSRect(x: x + 2, y: 27, width: 22, height: 2), NSColor(white: 0.33, alpha: 1))
            for k in 0..<3 { let a = q * 3 + CGFloat(k) * 2.1; fill(NSRect(x: x + 40 + cos(a) * 9, y: 12 + sin(a) * 8, width: 6, height: 6), col) }
        case .plane:                                                   // loops, leaving a trail
            for k in 0..<30 {
                let a = q * 2 - CGFloat(k) * 0.04
                fill(NSRect(x: x + 30 + cos(a * 2) * 24, y: 14 + sin(a * 3) * 9, width: 1, height: 1), col.withAlphaComponent(1 - CGFloat(k) / 30))
            }
            let a = q * 2
            drawMessenger(.plane, x: x + 20 + cos(a * 2) * 24, y: 8 + sin(a * 3) * 9, flip: false, t: t, wings: false)
        default:
            if let s = Self.sprite(m) { Cast.paint(s, x: x, top: 12 - abs(sin(q * 5)) * 2, px: 2, flip: true) }
        }
    }
}
