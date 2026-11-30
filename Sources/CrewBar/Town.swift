import AppKit

/// The desktop (Finder in front, no Finder window): the whole cast lives on the bar.
/// Everyone has a home spot with a dim backdrop; only the birds travel, and they fly
/// small and high so they never cross anyone. One chat at a time, so bubbles never stack.
///
///   [Kiki|perch] [Mochi|cushion] [Hoot|tree] [Clawd|desk] [Pip|shop] [Bao|chai] [Bolt|dock]
final class TownView: NSView {
    /// Claude is working: Clawd types at the laptop (else it naps on the desk).
    var busy = false
    static let width: CGFloat = 554          // the Clawd slot (104) + the main row (450)
    static let slot: CGFloat = 79
    static let height: CGFloat = 30

    enum Who: Int, CaseIterable { case kiki, mochi, hoot, clawd, pip, bao, bolt }
    static func sprite(_ w: Who) -> Sprite {
        switch w {
        case .kiki: return Cast.kiki
        case .mochi: return Cast.mochi
        case .hoot: return Cast.hoot
        case .clawd: return Cast.clawd
        case .pip: return Cast.pip
        case .bao: return Cast.bao
        case .bolt: return Cast.bolt
        }
    }
    static func homeX(_ w: Who) -> CGFloat { CGFloat(w.rawValue) * slot + 4 }
    static func charWidth(_ w: Who) -> CGFloat { CGFloat(sprite(w).rows[0].count) * 2 }
    /// Where each home's backdrop sits (x from the character's right edge + 4, and its width).
    static func propRect(_ w: Who) -> NSRect {
        let x = homeX(w) + charWidth(w) + 4
        switch w {
        case .kiki: return NSRect(x: x, y: 12, width: 16, height: 18)
        case .mochi: return NSRect(x: x, y: 22, width: 10, height: 8)
        case .hoot: return NSRect(x: x, y: 11, width: 22, height: 19)
        case .clawd: return NSRect(x: x, y: 13, width: 26, height: 17)
        case .pip: return NSRect(x: x, y: 12, width: 28, height: 18)
        case .bao: return NSRect(x: x, y: 12, width: 28, height: 18)
        case .bolt: return NSRect(x: x, y: 14, width: 14, height: 16)
        }
    }
    /// Top of each roof a bird can land on (feet point).
    static func perch(_ w: Who) -> NSPoint? {
        let r = propRect(w)
        switch w {
        case .kiki: return NSPoint(x: r.midX, y: 12)
        case .hoot: return NSPoint(x: r.midX, y: 11)
        case .pip: return NSPoint(x: r.midX, y: 12)
        case .bao: return NSPoint(x: r.maxX - 7, y: 12)
        case .bolt: return NSPoint(x: r.midX, y: 14)
        default: return nil
        }
    }

    /// Everything that stands on the ground; none of these may overlap (checked in SelfTest).
    static func groundRects() -> [NSRect] {
        Who.allCases.flatMap { w in [NSRect(x: homeX(w), y: 11, width: charWidth(w), height: 18), propRect(w)] }
    }

    // MARK: State

    private struct Bird { var x: CGFloat; var top: CGFloat; var px: CGFloat; var flip = false }
    private struct Waypoint { var x: CGFloat; var top: CGFloat; var px: CGFloat }
    private struct Event {
        var bird: Who?
        var path: [Waypoint] = []            // to the perch
        var lines: [(Who, String)]
        var phase = 0                         // 0 flying out, 1 talking, 2 flying back
        var segment = 0
        var segT: CGFloat = 0
        var talkT: CGFloat = 0
    }
    private var birds: [Who: Bird] = [:]
    private var event: Event?
    private var nextEvent: CGFloat = 2
    private var lastEvent = -1
    private var hop: [Who: CGFloat] = [:]
    private var mochiAwake = false
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private let start = CACurrentMediaTime()
    private lazy var stars: [NSPoint] = (0..<26).map { _ in
        NSPoint(x: .random(in: 4...(Self.width - 4)), y: .random(in: 1...8)) }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.width, height: Self.height) }
    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = [.direct]
        for w in [Who.kiki, .pip] { birds[w] = Bird(x: Self.homeX(w), top: groundTop(w, px: 2), px: 2) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { timer?.invalidate() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func groundTop(_ w: Who, px: CGFloat) -> CGFloat { 29 - CGFloat(Self.sprite(w).rows.count) * px }

    // MARK: Story

    private func makeEvent(_ k: Int) -> Event {
        func fly(_ b: Who, to host: Who, _ lines: [(Who, String)]) -> Event {
            let p = Self.perch(host)!, home = Self.homeX(b), w = 12 * 1.2
            let px = p.x - w / 2, ptop = p.y - 9 * 1.2
            return Event(bird: b, path: [Waypoint(x: home, top: 0, px: 1.2), Waypoint(x: px, top: 0, px: 1.2),
                                         Waypoint(x: px, top: ptop, px: 1.2)], lines: lines)
        }
        switch k {
        case 0: return fly(.kiki, to: .hoot, [(.hoot, "hoo, Kiki"), (.kiki, "hi Hoot!")])
        case 1: return fly(.kiki, to: .bao, [(.kiki, "one chai!"), (.bao, "coming")])
        case 2: return fly(.pip, to: .bolt, [(.bolt, "beep boop"), (.pip, "coo?")])
        case 3: return fly(.pip, to: .kiki, [(.kiki, "hey Pip"), (.pip, "new bag!")])
        case 4: return Event(lines: [(.bao, "chai, Pip?"), (.pip, "2 please")])
        case 5: return Event(lines: [(.mochi, "meow"), (.hoot, "shh, reading")])
        default: return Event(lines: busy ? [(.hoot, "busy?"), (.clawd, "on it!")] : [(.clawd, "zzz"), (.hoot, "let it nap")])
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - lastTick, 0.1))
        lastTick = now
        for (w, h) in hop { hop[w] = h > 0 ? h - dt : nil }

        if var e = event {
            if let b = e.bird, var bird = birds[b] {
                let home = Waypoint(x: Self.homeX(b), top: groundTop(b, px: 2), px: 2)
                let path = e.phase == 0 ? e.path : e.phase == 2 ? Array(e.path.reversed().dropFirst()) + [home] : []
                if e.phase != 1 {
                    let from = e.segment == 0 ? (e.phase == 0 ? home : e.path.last!) : path[e.segment - 1]
                    let to = path[e.segment]
                    let d = max(abs(to.x - from.x), abs(to.top - from.top) * 3)
                    e.segT += dt / max(0.3, d / 80)
                    let k = min(1, e.segT)
                    bird = Bird(x: from.x + (to.x - from.x) * k, top: from.top + (to.top - from.top) * k,
                                px: from.px + (to.px - from.px) * k, flip: to.x < from.x || (abs(to.x - from.x) < 0.5 && bird.flip))
                    birds[b] = bird
                    if e.segT >= 1 {
                        e.segT = 0; e.segment += 1
                        if e.segment == path.count {
                            e.segment = 0
                            if e.phase == 0 { e.phase = 1 } else { event = nil; nextEvent = .random(in: 3...6); needsDisplay = true; return }
                        }
                    }
                }
            }
            if e.phase == 1 || e.bird == nil {
                e.talkT += dt
                if e.lines.first?.0 == .mochi { mochiAwake = true }
                if e.talkT > CGFloat(e.lines.count) * 1.6 {
                    mochiAwake = false
                    if e.bird != nil { e.phase = 2; e.segment = 0; e.segT = 0 } else { event = nil; nextEvent = .random(in: 3...6) }
                }
            }
            if event != nil { event = e }
        } else {
            nextEvent -= dt
            if nextEvent <= 0 {
                var k = Int.random(in: 0...6)
                if k == lastEvent { k = (k + 1) % 7 }
                lastEvent = k
                event = makeEvent(k)
            }
        }
        needsDisplay = true
    }

    // MARK: Touch

    override func touchesBegan(with event: NSEvent) {
        guard let p = event.touches(matching: .began, in: self).first?.location(in: self) else { return }
        poke(at: p.x)
    }
    override func mouseDown(with event: NSEvent) { poke(at: convert(event.locationInWindow, from: nil).x) }
    private func poke(at x: CGFloat) {
        if let w = Who.allCases.first(where: { x >= Self.homeX($0) - 3 && x <= Self.homeX($0) + Self.charWidth($0) + 3 }) {
            hop[w] = 0.3
        }
    }

    // MARK: Drawing

    private func fill(_ c: NSColor, _ r: NSRect) { c.setFill(); r.fill() }
    private func hex(_ s: String) -> NSColor { NSColor(hex: s) ?? .gray }

    override func draw(_ dirtyRect: NSRect) {
        let t = CGFloat(CACurrentMediaTime() - start)
        let hour = Calendar.current.component(.hour, from: Date())
        let night = hour >= 19 || hour < 6
        if night {
            for (i, s) in stars.enumerated() {
                fill(sin(t * 1.5 + CGFloat(i)) > 0.3 ? hex("#5a6070") : hex("#2a2e36"), NSRect(x: s.x, y: s.y, width: 1, height: 1))
            }
        }
        fill(hex("#26262b"), NSRect(x: 0, y: 29, width: Self.width, height: 1))
        drawProps(t: t, night: night)

        let talking = event.flatMap { e -> (Who, String)? in
            guard e.phase == 1 || e.bird == nil else { return nil }
            let i = Int(e.talkT / 1.6)
            return i < e.lines.count ? e.lines[i] : nil
        }
        for w in Who.allCases {
            if let b = birds[w] {
                let flying = event?.bird == w && event?.phase != 1 && b.px < 2
                let bob = flying ? sin(t * 14) * 0.6 : 0
                var rows = Self.sprite(w).rows
                if flying, w == .pip { let up = Int(t * 10) % 2 == 0; rows[5] = up ? Cast.pipWingUp : Cast.pipWingDown; rows[6] = up ? Cast.pipWingDown : Cast.pipWingUp }
                if w == .pip, b.px == 2 {   // home: shopping bag at Pip's feet
                    fill(hex("#e8a040"), NSRect(x: b.x - 7, y: 22, width: 6, height: 7))
                    fill(hex("#b5792a"), NSRect(x: b.x - 6, y: 20, width: 4, height: 2))
                }
                Cast.paint(Self.sprite(w), rows: rows, x: b.x, top: b.top + bob - lift(w), px: b.px, flip: b.flip)
                continue
            }
            drawResident(w, t: t, night: night, saying: talking?.0 == w)
        }
        if let (w, line) = talking { bubble(line, over: w) }
    }

    private func lift(_ w: Who) -> CGFloat {
        guard let h = hop[w], h > 0 else { return 0 }
        return sin(h / 0.3 * .pi) * 4
    }

    private func drawResident(_ w: Who, t: CGFloat, night: Bool, saying: Bool) {
        let x = Self.homeX(w), up = lift(w)
        let blink = (t + CGFloat(w.rawValue)).truncatingRemainder(dividingBy: 3.3) < 0.14
        switch w {
        case .mochi:
            let awake = mochiAwake || up > 0
            let s = awake ? Cast.mochi : Cast.mochiAsleep
            Cast.paint(s, x: x, top: 29 - CGFloat(s.rows.count) * 2 - up + (awake ? 0 : sin(t * 1.4) * 0.4), px: 2)
            if !awake && !saying { zzz(x: x + 26, top: 14, t: t) }
        case .clawd:
            if busy || up > 0 || saying {
                Cast.paint(Cast.clawd, x: x, top: groundTop(.clawd, px: 2) - up + (busy ? sin(t * 9) * 0.4 : 0), px: 2)
                if busy, Int(t * 8) % 2 == 0 { fill(hex("#f2c14e"), NSRect(x: x + 30, y: 16, width: 2, height: 2)) }
            } else {
                // Napping on the desk: eyes shut, legs tucked.
                var rows = Array(Cast.clawd.rows.prefix(7))
                rows[1] = rows[1].replacingOccurrences(of: "E", with: "X")
                Cast.paint(Cast.clawd, rows: rows, x: x, top: 29 - 14, px: 2)
                zzz(x: x + 26, top: 12, t: t)
            }
        default:
            var recolor: [Character: NSColor] = [:]
            if blink, w != .bolt { recolor["E"] = Self.sprite(w).palette["X"] }
            let breathe = sin(t * 2 + CGFloat(w.rawValue)) * 0.4
            Cast.paint(Self.sprite(w), x: x, top: groundTop(w, px: 2) + breathe - up, px: 2, recolor: recolor)
            if w == .hoot {      // reading a little green sheet
                fill(hex("#2e9e5b"), NSRect(x: x + 17, y: 21, width: 7, height: 8))
                fill(hex("#bfe8cc"), NSRect(x: x + 18, y: 23, width: 5, height: 1))
                fill(hex("#bfe8cc"), NSRect(x: x + 18, y: 26, width: 5, height: 1))
            }
            if w == .bao {       // chai cup
                fill(hex("#e8e2d6"), NSRect(x: x + 22, y: 22, width: 5, height: 6))
                fill(hex("#a0663a"), NSRect(x: x + 23, y: 23, width: 3, height: 1))
            }
        }
    }

    private func zzz(x: CGFloat, top: CGFloat, t: CGFloat) {
        for k in 0..<2 {
            let ph = (t * 0.5 + CGFloat(k) / 2).truncatingRemainder(dividingBy: 1)
            let s = NSAttributedString(string: "z", attributes: [
                .font: NSFont.systemFont(ofSize: 7 + ph * 2, weight: .bold),
                .foregroundColor: NSColor(srgbRed: 0.56, green: 0.7, blue: 1, alpha: 1 - ph)])
            s.draw(at: NSPoint(x: x + ph * 4, y: top - ph * 8))
        }
    }

    private func drawProps(t: CGFloat, night: Bool) {
        let wood = hex("#4a3a2a"), dark = hex("#2b2b31")
        // Kiki's perch
        var r = Self.propRect(.kiki)
        fill(wood, NSRect(x: r.midX - 1, y: 13, width: 2, height: 16)); fill(hex("#5a4632"), NSRect(x: r.minX, y: 12, width: r.width, height: 2))
        // Mochi's cushion (under Mochi) and a yarn ball
        r = Self.propRect(.mochi)
        hex("#3a2430").setFill()
        NSBezierPath(ovalIn: NSRect(x: Self.homeX(.mochi) - 2, y: 26, width: Self.charWidth(.mochi) + 4, height: 4)).fill()
        hex("#6a4a8a").setFill(); NSBezierPath(ovalIn: NSRect(x: r.minX + 1, y: 23, width: 7, height: 6)).fill()
        // Hoot's tree
        r = Self.propRect(.hoot)
        fill(hex("#3b2a1c"), NSRect(x: r.midX - 1.5, y: 21, width: 3, height: 8))
        hex("#1f3a26").setFill(); NSBezierPath(ovalIn: NSRect(x: r.minX, y: 11, width: r.width, height: 12)).fill()
        // Clawd's desk and laptop
        r = Self.propRect(.clawd)
        fill(dark, NSRect(x: r.minX, y: 21, width: r.width, height: 2))
        fill(dark, NSRect(x: r.minX + 2, y: 23, width: 2, height: 6)); fill(dark, NSRect(x: r.maxX - 4, y: 23, width: 2, height: 6))
        fill(hex("#3a3a42"), NSRect(x: r.minX + 6, y: 13, width: 14, height: 8))
        let glow = busy && sin(t * 9) > -0.4
        fill(glow ? hex("#5fb6e8") : hex("#22303a"), NSRect(x: r.minX + 7, y: 14, width: 12, height: 6))
        fill(hex("#555560"), NSRect(x: r.minX + 4, y: 20, width: 18, height: 1))
        // Pip's shop: striped awning, posts, counter with goods
        r = Self.propRect(.pip)
        for i in 0..<7 { fill(i % 2 == 0 ? hex("#7a3a2e") : hex("#3a2f22"), NSRect(x: r.minX + CGFloat(i) * 4, y: 12, width: 4, height: 4)) }
        fill(wood, NSRect(x: r.minX + 1, y: 16, width: 2, height: 13)); fill(wood, NSRect(x: r.maxX - 3, y: 16, width: 2, height: 13))
        fill(hex("#3a2f22"), NSRect(x: r.minX, y: 24, width: r.width, height: 2))
        fill(hex("#8a6a2a"), NSRect(x: r.minX + 6, y: 20, width: 5, height: 4))
        fill(hex("#2e6a4a"), NSRect(x: r.minX + 13, y: 21, width: 4, height: 3))
        fill(hex("#6a3a5a"), NSRect(x: r.minX + 19, y: 20, width: 4, height: 4))
        // Bao's chai stall: kettle with steam, sign with a cup
        r = Self.propRect(.bao)
        fill(hex("#5a5a5a"), NSRect(x: r.minX + 3, y: 22, width: 10, height: 7)); fill(hex("#5a5a5a"), NSRect(x: r.minX + 6, y: 20, width: 4, height: 2))
        fill(hex("#5a5a5a"), NSRect(x: r.minX + 13, y: 23, width: 3, height: 2))
        if Int(t * 3) % 2 == 0 { fill(hex("#777777"), NSRect(x: r.minX + 7, y: 16 - (t * 4).truncatingRemainder(dividingBy: 3), width: 1, height: 2)) }
        fill(wood, NSRect(x: r.maxX - 8, y: 18, width: 2, height: 11))
        fill(hex("#2e2a24"), NSRect(x: r.maxX - 14, y: 12, width: 14, height: 6))
        fill(hex("#c9a36a"), NSRect(x: r.maxX - 9, y: 13, width: 4, height: 4)); fill(hex("#c9a36a"), NSRect(x: r.maxX - 5, y: 14, width: 1, height: 2))
        // Bolt's charging dock: the bar fills up
        r = Self.propRect(.bolt)
        fill(hex("#2b2f36"), r.insetBy(dx: 1, dy: 0))
        fill(hex("#3fd3e6"), NSRect(x: r.midX - 2, y: 17, width: 4, height: 4))
        let level = (t / 20).truncatingRemainder(dividingBy: 1)
        fill(level > 0.8 ? hex("#5cd65c") : hex("#c9a23a"), NSRect(x: r.minX + 3, y: 23 + 5 * (1 - level), width: r.width - 6, height: 5 * level))
    }

    private func bubble(_ text: String, over w: Who) {
        let s = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 8.5, weight: .semibold), .foregroundColor: NSColor(white: 0.08, alpha: 1)])
        let bw = s.size().width + 8
        var x: CGFloat
        if let b = birds[w], b.px < 2 {
            x = b.x + 12 * b.px + 2          // beside the perched bird
        } else {
            x = Self.homeX(w) + Self.charWidth(w) - bw   // above the head, growing left (away from roofs)
        }
        x = min(max(0, x), Self.width - bw)
        NSColor(white: 0.95, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: bw, height: 10.5), xRadius: 4, yRadius: 4).fill()
        s.draw(at: NSPoint(x: x + 4, y: 0))
    }
}
