import AppKit

/// Sonu: a sleepy grey drop with a curled top, the pet in the Control Strip. Next to him, one
/// short value (usage, time left, week, battery…) that changes every 10 minutes, or on a tap. His mood follows CrewBar's
/// data, never a pop-up: floats while Claude works, "!" when Claude needs you, sweats over 75 %,
/// sleeps at the limit, drowsy on low battery, ⚡ charging, blush and hop when a job is done,
/// drifts when idle, moon at night.
/// Calm on purpose: slow breathing, rare blinks, a yawn, stretch or look-around every few minutes.
/// With config "weather": a muffler when cold, snow, rain, wind streaks, or sweat and sun when hot.
/// Gestures: tap (giggles, next value), double tap (a surprised spin, then onTap), hold (cuddles,
/// then onLongPress), drag sideways (floats along, drifts back). Touch rules: docs/TOUCH.md.
final class SonuView: NSView {
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    /// CrewBar's mood for the strip (Claude's work, battery, night…).
    var mood: ClawdView.Mood = .idle
    /// The 5-hour usage, 0…100+: over 75 he sweats, at 100 he sleeps.
    var usage: Double?
    /// The weather outside (nil: off or offline, nothing drawn).
    var weather: WeatherNow?
    /// Normally Sonu shows the first line (usage). Every 10 minutes, or on a tap, he shows one of
    /// the others for 10 s, then goes back.
    static let lineSeconds: CFTimeInterval = 600, peekSeconds: CFTimeInterval = 10
    /// The rotating lines: (top, bottom, colour of the top line).
    var lines: [(String, String, NSColor)] = [] { didSet { if lines.count != oldValue.count { idx = 0 } } }

    private var idx = 0, lineAt = CACurrentMediaTime(), extraUntil: CFTimeInterval = 0, wasExtra = false
    /// Which line is on show now: an extra one for its 10 s, else the first.
    private var shownLine: Int { lines.count > 1 && CACurrentMediaTime() < extraUntil ? 1 + idx % (lines.count - 1) : 0 }
    private func peekNext(_ now: CFTimeInterval) {
        guard lines.count > 1 else { return }
        if wasExtra || now >= extraUntil { idx += now < extraUntil ? 1 : 0 }
        extraUntil = now + Self.peekSeconds; lineAt = now; wasExtra = true
    }
    private var timer: Timer?, holdTimer: Timer?
    private var react: String?, reactUntil: CFTimeInterval = 0
    private var lastTap: CFTimeInterval = 0, startX: CGFloat = 0, dragX: CGFloat = 0, dragging = false, held = false
    private var look: CGFloat = 0, lookUntil: CFTimeInterval = 0, blinkAt: CFTimeInterval = 0
    private var idleAt = CACurrentMediaTime() + 90   // next yawn / stretch / look-around

    // The Control Strip caps an item at ~58 pt (measured on the bar): Sonu plus one short value.
    static let petWidth: CGFloat = 25, textWidth: CGFloat = 33
    override var intrinsicContentSize: NSSize { NSSize(width: Self.petWidth + (lines.isEmpty ? 4 : Self.textWidth), height: 30) }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); allowedTouchTypes = [.direct] }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { timer?.invalidate(); holdTimer?.invalidate() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { return }
        // 12 fps is plenty for a calm pet; off screen it stops.
        timer = Timer.duringTouches(1.0 / 12, repeats: true) { [weak self] _ in
            guard let self = self, !self.isHiddenOrHasHiddenAncestor else { return }
            let now = CACurrentMediaTime()
            if now - self.lineAt > Self.lineSeconds { self.idx += 1; self.peekNext(now) }
            if self.wasExtra && now >= self.extraUntil { self.wasExtra = false; self.lineAt = now }   // back to usage, with a fade
            if now > self.idleAt {   // a small action every 2–5 minutes, only when nothing else is going on
                if self.shownMood == "calm" { self.act(["yawn", "stretch", "peek"].randomElement()!, 3) }
                self.idleAt = now + Double.random(in: 120...300)
            }
            self.needsDisplay = true
        }
    }

    // MARK: Gestures (touch and mouse, the same code)

    override func touchesBegan(with e: NSEvent) { TouchGate.saw(e); begin(e.touches(matching: .began, in: self).first?.location(in: self).x ?? 0) }
    override func touchesMoved(with e: NSEvent) { TouchGate.saw(e); if let x = e.touches(matching: .moved, in: self).first?.location(in: self).x { drag(x) } }
    override func touchesEnded(with e: NSEvent) { end(blocked: TouchGate.blocked(e)) }
    override func touchesCancelled(with e: NSEvent) { holdTimer?.invalidate(); dragging = false }
    override func mouseDown(with e: NSEvent) { begin(convert(e.locationInWindow, from: nil).x) }
    override func mouseDragged(with e: NSEvent) { drag(convert(e.locationInWindow, from: nil).x) }
    override func mouseUp(with e: NSEvent) { end(blocked: false) }

    private func begin(_ x: CGFloat) {
        startX = x; dragging = false; held = false
        holdTimer?.invalidate()
        holdTimer = Timer.duringTouches(0.6, repeats: false) { [weak self] _ in
            guard let self = self, !self.dragging else { return }
            self.held = true
            self.act("cuddle", 2.6)
            self.onLongPress?()
        }
    }
    private func drag(_ x: CGFloat) {
        if abs(x - startX) > 6 { dragging = true; holdTimer?.invalidate() }
        if dragging { dragX = max(-12, min(12, x - startX)) }
    }
    private func end(blocked: Bool) {
        holdTimer?.invalidate()
        defer { dragging = false }
        guard !blocked, !held, !dragging else { return }
        let now = CACurrentMediaTime()
        if now - lastTap < 0.32 {   // double tap: undo the first tap's value step, spin, open the home bar
            extraUntil = 0; lastTap = 0
            act("spin", 0.9); onTap?(); return
        }
        lastTap = now
        peekNext(now)   // tap: another value for 10 s (each tap the next one)
        act("tickle", 0.9)
    }
    private func act(_ r: String, _ secs: Double) { react = r; reactUntil = CACurrentMediaTime() + secs }

    // MARK: Mood

    private var shownMood: String {
        if let r = react, CACurrentMediaTime() < reactUntil { return r }
        if let u = usage, u >= 100 { return "limit" }
        switch mood {
        case .asking: return "ask"
        case .thinking: return "think"
        case .researching, .editing, .running, .skills, .agents, .compacting: return "work"
        case .done: return "done"
        case .lowBattery: return "low"
        case .charging: return "charge"
        case .night: return "night"
        case .sleeping: return "drift"
        default: break
        }
        if let u = usage, u >= 75 { return "warn" }
        return "calm"
    }

    // MARK: Drawing (design space 240 × 300, scaled into the strip)

    private static let ink = NSColor(srgbRed: 0.14, green: 0.15, blue: 0.18, alpha: 1)
    private static let felt = NSColor(srgbRed: 0.78, green: 0.79, blue: 0.82, alpha: 1)
    private static let shade = NSColor(srgbRed: 0.55, green: 0.57, blue: 0.61, alpha: 1)

    override func draw(_ dirtyRect: NSRect) {
        let t = CACurrentMediaTime(), m = shownMood
        if t > lookUntil { look = [0, 0, 0, -5, 5].randomElement()!; lookUntil = t + 6 + Double.random(in: 0...8) }
        if m == "peek" { look = (reactUntil - t) > 1.5 ? -6 : 6 }
        let blink = t > blinkAt && t < blinkAt + 0.18
        if t > blinkAt + 0.18 { blinkAt = t + 4 + Double.random(in: 0...5) }
        if !dragging { dragX *= 0.85 }

        // Glow behind him (pulses when working or charging; dim at the limit or on low battery).
        // A faint haze behind him (not a disc): brighter when working or charging, dim at the limit.
        let glow: CGFloat = m == "limit" || m == "low" ? 0.03 : m == "work" || m == "charge" ? 0.10 + 0.06 * CGFloat(sin(t * 1.6)) : 0.05 + 0.02 * CGFloat(sin(t * 0.8))
        if let g = NSGradient(colors: [NSColor(srgbRed: 0.82, green: 0.89, blue: 1, alpha: glow), NSColor(srgbRed: 0.82, green: 0.89, blue: 1, alpha: 0)]) {
            g.draw(in: NSBezierPath(ovalIn: NSRect(x: 0, y: 1, width: Self.petWidth, height: bounds.height - 2)), relativeCenterPosition: .zero)   // round, no edges
        }
        if let w = weather { drawWeatherBehind(w, t: t) }

        NSGraphicsContext.saveGraphicsState()
        let k = bounds.height / 310   // fits the curl in; centred in his slot
        var lift = sin(t * 0.9) * 3, rot = 0.0, sx = 1 + sin(t * 0.9) * 0.014   // slow breathing
        if m == "work" { lift = -14 + sin(t * 1.5) * 5 }
        if m == "done" { lift = -abs(sin(t * 4)) * 18 }
        if m == "stretch" { let s = sin(min(1, (3 - (reactUntil - t)) / 3) * .pi); sx = 1 - 0.07 * s; lift = -6 * s }
        if m == "yawn" { sx = 1 + 0.03 * sin(min(1, (3 - (reactUntil - t)) / 3) * .pi) }
        if m == "tickle" { rot = sin(t * 28) * 4 }
        if m == "spin" { rot = (1 - (reactUntil - t) / 0.9) * 360 }
        if m == "drift" || m == "night" { rot = -80; lift = -58 + sin(t * 1.1) * 6 }
        let tr = NSAffineTransform()
        tr.translateX(by: dragX + (Self.petWidth - 240 * bounds.height / 310) / 2, yBy: 0.5)
        tr.scale(by: k)
        tr.translateX(by: 0, yBy: CGFloat(lift))
        tr.translateX(by: 120, yBy: 240); tr.rotate(byDegrees: CGFloat(rot)); tr.translateX(by: -120, yBy: -240)
        tr.translateX(by: 120, yBy: 280); tr.scaleX(by: CGFloat(sx), yBy: CGFloat(2 - sx)); tr.translateX(by: -120, yBy: -280)
        tr.concat()
        drawSonu(m, t: t, blink: blink)
        NSGraphicsContext.restoreGraphicsState()

        drawLines(t)
    }

    private func drawSonu(_ m: String, t: Double, blink: Bool) {
        let A = CastArt.self
        let line = { (p: NSBezierPath, w: CGFloat) in p.lineWidth = w; Self.ink.setStroke(); p.stroke() }
        // feet
        for x in [98.0, 142.0] as [CGFloat] { let f = A.oval(x, 276, 15, 12); Self.shade.setFill(); f.fill(); line(f, 3) }
        // arms (raised when happy, hugging when cuddled)
        let up = m == "done" || m == "tickle" || m == "stretch"
        for (i, side) in [(0, -1.0), (1, 1.0)] {
            let base = NSPoint(x: i == 0 ? 52 : 188, y: 214)
            let a = up ? CGFloat(side) * (30 + 8 * CGFloat(sin(t * (m == "stretch" ? 2 : 9)))) : m == "cuddle" ? CGFloat(-side) * 20 : CGFloat(side * sin(t * 0.9) * 3)
            let p = A.oval(base.x + CGFloat(side) * 8, 228, 11, 17)
            var at = AffineTransform(translationByX: base.x, byY: base.y); at.rotate(byDegrees: a); at.translate(x: -base.x, y: -base.y)
            p.transform(using: at)
            Self.felt.setFill(); p.fill(); line(p, 3)
        }
        // body: a teardrop
        let b = NSBezierPath()
        b.move(to: A.pt(120, 56))
        b.curve(to: A.pt(196, 212), controlPoint1: A.pt(128, 96), controlPoint2: A.pt(196, 150))
        b.curve(to: A.pt(120, 280), controlPoint1: A.pt(196, 256), controlPoint2: A.pt(162, 280))
        b.curve(to: A.pt(44, 212), controlPoint1: A.pt(78, 280), controlPoint2: A.pt(44, 256))
        b.curve(to: A.pt(120, 56), controlPoint1: A.pt(44, 150), controlPoint2: A.pt(112, 96))
        Self.felt.setFill(); b.fill()
        NSColor(white: 1, alpha: 0.22).setFill(); A.oval(98, 190, 34, 44).fill()        // soft light
        NSColor(white: 0, alpha: 0.10).setFill(); A.oval(150, 238, 40, 34).fill()       // soft shadow
        line(b, 3)
        if let w = weather, w.cold { drawMuffler(t: t, windy: w.windy) }
        // the curl on top (sways; taps slowly when thinking; leans in the wind)
        let lean = weather?.windy == true ? 16 + sin(t * 3) * 5 : 0
        let sway = lean + (m == "work" ? sin(t * 3) * 9 : m == "think" ? sin(t * 1.5) * 6 : sin(t * 0.8) * 3)
        let c = NSBezierPath()
        c.move(to: A.pt(120, 60))
        c.curve(to: A.pt(146, 18), controlPoint1: A.pt(116, 36), controlPoint2: A.pt(128, 16))
        c.curve(to: A.pt(154, 47), controlPoint1: A.pt(162, 20), controlPoint2: A.pt(166, 40))
        c.curve(to: A.pt(140, 34), controlPoint1: A.pt(144, 53), controlPoint2: A.pt(134, 44))
        var ct = AffineTransform(translationByX: 120, byY: 60); ct.rotate(byDegrees: CGFloat(sway)); ct.translate(x: -120, y: -60)
        c.transform(using: ct)
        c.lineWidth = 14; c.lineCapStyle = .round; Self.felt.setStroke(); c.stroke()
        // face
        let surprised = m == "ask" || m == "spin"
        let shut = blink || m == "limit" || m == "cuddle" || m == "drift" || m == "night" || m == "yawn" || m == "stretch"
        let happy = m == "done" || m == "tickle"
        let drowsy = m == "low"
        let fx = CGFloat(m == "drift" || m == "night" || m == "limit" ? 0 : look), fy: CGFloat = m == "think" ? -6 : 0
        if happy || m == "cuddle" || surprised {
            NSColor(srgbRed: 1, green: 0.56, blue: 0.64, alpha: surprised ? 0.35 : 0.55).setFill()
            A.oval(84 + fx, 214, 16, 8).fill(); A.oval(156 + fx, 214, 16, 8).fill()
        }
        for cx in [91.0, 149.0] as [CGFloat] {
            let x = cx + fx, y = 198 + fy
            if surprised {
                let o = A.oval(x, y, 8, 8); NSColor.white.setFill(); o.fill(); line(o, 2.4)
                Self.ink.setFill(); A.oval(x, y, 3.5, 3.5).fill()
            } else if shut || happy {
                let p = NSBezierPath(); p.move(to: A.pt(x - 12, y + (happy ? 2 : 1)))
                p.curve(to: A.pt(x + 12, y + (happy ? 2 : 1)), controlPoint1: A.pt(x, y + (happy ? -9 : 5)), controlPoint2: A.pt(x, y + (happy ? -9 : 5)))
                p.lineCapStyle = .round; line(p, 3)
            } else {
                // half-lidded: an iris under a heavy lid
                Self.ink.setFill(); A.oval(x, y + (drowsy ? 2 : 1), 10, drowsy ? 3 : 5).fill()
                let lid = NSBezierPath(); lid.move(to: A.pt(x - 13, y - 1)); lid.curve(to: A.pt(x + 13, y - 1), controlPoint1: A.pt(x, y - 7), controlPoint2: A.pt(x, y - 7))
                lid.lineCapStyle = .round; line(lid, 3)
            }
            // brows (worried when usage is high)
            let brow = NSBezierPath(); let worry = m == "warn"
            brow.move(to: A.pt(x - 12, y - 12 + (worry && cx > 120 ? -3 : 0))); brow.line(to: A.pt(x + 12, y - 12 + (worry && cx < 120 ? -3 : 0)))
            brow.lineCapStyle = .round; brow.lineWidth = 2.4; NSColor(white: 0.36, alpha: 1).setStroke(); brow.stroke()
        }
        if surprised { Self.ink.setFill(); A.oval(120 + fx, 218, 4.5, 5.5).fill() }
        else if m == "yawn" {   // a slow round yawn
            let o = max(0, sin(min(1, (3 - (reactUntil - t)) / 3) * .pi))
            let mo = A.oval(120, 220, 7, 3 + 8 * CGFloat(o)); NSColor(srgbRed: 0.45, green: 0.2, blue: 0.25, alpha: 1).setFill(); mo.fill(); line(mo, 2.4)
        }
        else {
            let mo = NSBezierPath(); mo.move(to: A.pt(112 + fx, 214)); mo.curve(to: A.pt(128 + fx, 214), controlPoint1: A.pt(120 + fx, happy ? 224 : m == "warn" ? 210 : 219), controlPoint2: A.pt(120 + fx, happy ? 224 : m == "warn" ? 210 : 219))
            mo.lineCapStyle = .round; line(mo, 3)
        }
        // signs
        func sign(_ s: String, _ x: CGFloat, _ y: CGFloat, _ c: NSColor, _ size: CGFloat = 40) {
            NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: c]).draw(at: A.pt(x, y))
        }
        if m == "ask" { sign("!", 160, -4, NSColor(srgbRed: 1, green: 0.35, blue: 0.48, alpha: CGFloat(0.6 + 0.4 * sin(t * 6)))) }
        if m == "think" { sign("?", 158, 0, NSColor(srgbRed: 0.62, green: 0.75, blue: 1, alpha: 0.9)) }
        if m == "limit" || m == "cuddle" || m == "night" { sign("z", 168, 70 - CGFloat((t * 14).truncatingRemainder(dividingBy: 22)), NSColor(white: 0.78, alpha: 0.9), 34) }
        if m == "warn" || weather?.hot == true { NSColor(srgbRed: 0.5, green: 0.82, blue: 1, alpha: 0.9).setFill(); A.oval(186, 150 + CGFloat((t * 16).truncatingRemainder(dividingBy: 26)), 6, 7).fill() }
        if m == "done" || m == "cuddle" { sign("♥", 166, 96 - CGFloat((t * 12).truncatingRemainder(dividingBy: 24)), NSColor(srgbRed: 1, green: 0.42, blue: 0.54, alpha: 0.9), 34) }
        if m == "charge" { sign("⚡", 168, 130, NSColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: CGFloat(0.6 + 0.4 * sin(t * 5))), 34) }
    }

    /// A little knitted muffler round his neck: two colours, the end flutters (more in the wind).
    private func drawMuffler(t: Double, windy: Bool) {
        let A = CastArt.self
        let red = NSColor(srgbRed: 0.86, green: 0.27, blue: 0.3, alpha: 1), cream = NSColor(srgbRed: 0.98, green: 0.93, blue: 0.82, alpha: 1)
        let band = NSBezierPath(roundedRect: NSRect(x: 66, y: 146, width: 108, height: 24), xRadius: 12, yRadius: 12)
        red.setFill(); band.fill()
        cream.setFill(); for x in stride(from: 80.0, to: 170, by: 22) as StrideTo<CGFloat> { NSBezierPath(rect: NSRect(x: x, y: 147, width: 8, height: 22)).fill() }
        Self.ink.setStroke(); band.lineWidth = 3; band.stroke()
        let flap = CGFloat(sin(t * (windy ? 6 : 1.5))) * (windy ? 10 : 3)
        let end = NSBezierPath()
        end.move(to: A.pt(160, 164)); end.line(to: A.pt(180 + flap, 196)); end.line(to: A.pt(196 + flap, 190)); end.line(to: A.pt(176, 160)); end.close()
        red.setFill(); end.fill()
        cream.setFill(); NSBezierPath(rect: NSRect(x: 172 + flap * 0.6, y: 176, width: 14, height: 6)).fill()
        end.lineWidth = 3; end.stroke()
    }

    /// Behind him, in his slot: snow, rain, wind streaks, the sun. Slow and sparse.
    private func drawWeatherBehind(_ w: WeatherNow, t: Double) {
        let W = Self.petWidth, H = bounds.height
        func fall(_ i: Int, speed: Double) -> (CGFloat, CGFloat) {
            let x = CGFloat((Double(i) * 7.3).truncatingRemainder(dividingBy: Double(W) - 2)) + 1
            let y = CGFloat((t * speed + Double(i) * 9.7).truncatingRemainder(dividingBy: Double(H)))
            return (x, y)
        }
        if w.hot {
            NSColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: 0.8).setFill()
            NSBezierPath(ovalIn: NSRect(x: 0.5, y: 0.5, width: 6, height: 6)).fill()
        }
        if w.snow {
            NSColor(white: 1, alpha: 0.75).setFill()
            for i in 0..<5 { let (x, y) = fall(i, speed: 3); NSBezierPath(ovalIn: NSRect(x: x + CGFloat(sin(t + Double(i))), y: y, width: 1.6, height: 1.6)).fill() }
        } else if w.rain {
            NSColor(srgbRed: 0.55, green: 0.75, blue: 1, alpha: 0.6).setStroke()
            for i in 0..<6 { let (x, y) = fall(i, speed: 14); let d = NSBezierPath(); d.move(to: NSPoint(x: x, y: y)); d.line(to: NSPoint(x: x - 0.6, y: y + 2.5)); d.lineWidth = 0.8; d.stroke() }
        }
        if w.windy {
            NSColor(white: 1, alpha: 0.35).setStroke()
            for i in 0..<3 {
                let x = CGFloat((t * 10 + Double(i) * 11).truncatingRemainder(dividingBy: Double(W) + 8)) - 8
                let y = 6 + CGFloat(i) * 8, s = NSBezierPath(); s.move(to: NSPoint(x: x, y: y)); s.line(to: NSPoint(x: x + 6, y: y)); s.lineWidth = 0.7; s.stroke()
            }
        }
    }

    private func drawLines(_ t: CFTimeInterval) {
        guard !lines.isEmpty else { return }
        let (top, bottom, color) = lines[min(shownLine, lines.count - 1)]
        // Fade over the first 0.25 s of each line.
        let a = CGFloat(min(1, (t - lineAt) / 0.25))
        let x = Self.petWidth + 1, w = bounds.width - x - 1
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: top, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
                                                     .foregroundColor: color.withAlphaComponent(a), .paragraphStyle: p])
            .draw(with: NSRect(x: x, y: 2, width: w, height: 14), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        NSAttributedString(string: bottom, attributes: [.font: NSFont.systemFont(ofSize: 8, weight: .medium),
                                                        .foregroundColor: NSColor(white: 0.6, alpha: a), .paragraphStyle: p])
            .draw(with: NSRect(x: x, y: 16, width: w, height: 12), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
