import AppKit

/// Sonu: a sleepy grey drop with a curled top, the pet in the Control Strip. Next to him, one
/// short value (usage, time left, week, battery…) that changes every 10 minutes, or on a tap. His mood follows CrewBar's
/// data, never a pop-up: floats while Claude works, "!" when Claude needs you, sweats over 75 %,
/// sleeps at the limit, drowsy on low battery, ⚡ charging, blush and hop when a job is done,
/// drifts when idle, moon at night.
/// Calm on purpose: slow breathing, rare blinks, a yawn, stretch or look-around every few minutes.
/// Big glossy eyes under sleepy lids (wide with sparkles on a tap), a soft tint by mood, a slow
/// colour shimmer on his curl, a small hop when his value changes.
/// With config "weather": a muffler when cold, snow, rain, wind streaks, or sweat and sun when hot.
/// Gestures: tap (big smile, next value), double tap (a surprised spin, then onTap), hold (cuddles,
/// then onLongPress, then naps ~20 s), drag sideways (floats along, drifts back). Disturb him (3 quick taps, or a tap or drag while he sleeps) and he's angry for 3 s, then a "hmph". Touch rules: docs/TOUCH.md.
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
    /// What follows the current reaction (angry → hmph, cuddle → nap), and recent tap times.
    private var next: (String, Double)?, taps: [CFTimeInterval] = []
    private var asleep: Bool { ["drift", "night", "limit", "nap"].contains(shownMood) }
    private var doubleTimer: Timer?, startX: CGFloat = 0, dragX: CGFloat = 0, dragging = false, held = false
    private var look: CGFloat = 0, lookUntil: CFTimeInterval = 0, blinkAt: CFTimeInterval = 0
    private var idleAt = CACurrentMediaTime() + 90   // next yawn / stretch / look-around
    /// His colour now (r, g, b), easing toward the mood's tint; a hop starts when the shown value changes.
    private var tint: (CGFloat, CGFloat, CGFloat) = (0.74, 0.81, 0.93), hopAt: CFTimeInterval = 0, shownText = ""
    private var felt: NSColor { NSColor(srgbRed: tint.0, green: tint.1, blue: tint.2, alpha: 1) }
    private var shade: NSColor { NSColor(srgbRed: tint.0 * 0.72, green: tint.1 * 0.72, blue: tint.2 * 0.74, alpha: 1) }
    /// The mood's soft tint: cool blue calm, peach done, pink on a tap, amber worried, lavender asleep.
    static func tint(_ m: String) -> (CGFloat, CGFloat, CGFloat) {
        switch m {
        case "done": return (1.0, 0.83, 0.72)
        case "angry": return (0.98, 0.36, 0.34)
        case "hmph": return (0.96, 0.8, 0.68)
        case "nap": return (0.8, 0.77, 0.95)
        case "tickle", "cuddle", "spin": return (1.0, 0.78, 0.85)
        case "warn": return (0.98, 0.84, 0.6)
        case "night", "drift", "limit": return (0.8, 0.77, 0.95)
        case "charge": return (0.98, 0.9, 0.68)
        case "low": return (0.77, 0.78, 0.81)
        default: return (0.74, 0.81, 0.93)
        }
    }

    // The Control Strip caps an item at ~58 pt (measured on the bar): Sonu plus one short value.
    static let petWidth: CGFloat = 25, textWidth: CGFloat = 33
    override var intrinsicContentSize: NSSize { NSSize(width: Self.petWidth + (lines.isEmpty ? 4 : Self.textWidth), height: 30) }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); allowedTouchTypes = [.direct] }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { timer?.invalidate(); holdTimer?.invalidate(); doubleTimer?.invalidate() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { return }
        // 12 fps is plenty for a calm pet; off screen it stops.
        timer = Timer.duringTouches(1.0 / 12, repeats: true) { [weak self] _ in
            guard let self = self, !self.isHiddenOrHasHiddenAncestor else { return }
            let now = CACurrentMediaTime()
            if let n = self.next, now >= self.reactUntil { self.next = nil; self.act(n.0, n.1) }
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
            self.act("cuddle", 2.6); self.next = ("nap", 20)   // a cuddle, then a short nap
            self.onLongPress?()
        }
    }
    private func drag(_ x: CGFloat) {
        if abs(x - startX) > 6 && !dragging { dragging = true; holdTimer?.invalidate(); if asleep { disturb() } }
        if dragging { dragX = max(-12, min(12, x - startX)) }
    }
    private func end(blocked: Bool) {
        holdTimer?.invalidate()
        defer { dragging = false }
        guard !blocked, !held, !dragging else { return }
        let now = CACurrentMediaTime()
        taps = taps.filter { now - $0 < 2 } + [now]
        let annoyed = asleep || shownMood == "angry"   // woken up, or still cross
        switch Self.tapCount(taps) {
        case 1:   // tap: another value for 10 s (each tap the next one), and a smile
            peekNext(now)
            if annoyed { disturb() } else { act("tickle", 1.2) }
        case 2:   // double tap: undo the first tap's value step; spin + home bar only if no third tap follows
            extraUntil = 0
            doubleTimer?.invalidate()
            doubleTimer = Timer.duringTouches(Self.tapGap, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                if !annoyed { self.act("spin", 0.9) }
                self.onTap?()
            }
        default:   // three (or more) quick taps: that's too much
            doubleTimer?.invalidate(); doubleTimer = nil
            disturb()
        }
    }
    /// Taps closer than this belong together; a double tap waits this long for a third.
    static let tapGap: CFTimeInterval = 0.4
    /// How many taps in the current burst (each within `tapGap` of the last, all within 1.2 s).
    static func tapCount(_ taps: [CFTimeInterval]) -> Int {
        guard let last = taps.last else { return 0 }
        var n = 1
        for (a, b) in zip(taps.dropLast().reversed(), taps.reversed()) {
            guard b - a < tapGap, last - a <= 1.2 else { break }
            n += 1
        }
        return n
    }
    private func act(_ r: String, _ secs: Double) { react = r; reactUntil = CACurrentMediaTime() + secs; if r != "cuddle" { next = nil } }
    /// Angry for 3 s (stomps, steams), then a sulky "hmph".
    private func disturb() { act("angry", 3); next = ("hmph", 1.6) }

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

    override func draw(_ dirtyRect: NSRect) {
        let t = CACurrentMediaTime(), m = shownMood
        if t > lookUntil { look = [0, 0, 0, -5, 5].randomElement()!; lookUntil = t + 6 + Double.random(in: 0...8) }
        if m == "peek" { look = (reactUntil - t) > 1.5 ? -6 : 6 }
        let blink = t > blinkAt && t < blinkAt + 0.18
        if t > blinkAt + 0.18 { blinkAt = t + 4 + Double.random(in: 0...5) }
        if !dragging { dragX *= 0.85 }
        let goal = Self.tint(m)   // ease into the mood's colour over ~1 s
        let e: CGFloat = m == "angry" ? 0.4 : 0.08   // anger flushes red at once
        tint = (tint.0 + (goal.0 - tint.0) * e, tint.1 + (goal.1 - tint.1) * e, tint.2 + (goal.2 - tint.2) * e)
        if let l = lines.isEmpty ? nil : lines[min(shownLine, lines.count - 1)], l.0 + l.1 != shownText {
            if !shownText.isEmpty { hopAt = t }   // a new value: a little hop
            shownText = l.0 + l.1
        }

        // Glow behind him (pulses when working or charging; dim at the limit or on low battery).
        // A faint haze behind him (not a disc): brighter when working or charging, dim at the limit.
        let glow: CGFloat = m == "limit" || m == "low" ? 0.03 : m == "work" || m == "charge" ? 0.10 + 0.06 * CGFloat(sin(t * 1.6)) : 0.05 + 0.02 * CGFloat(sin(t * 0.8))
        if let g = NSGradient(colors: [felt.withAlphaComponent(glow * 1.6), felt.withAlphaComponent(0)]) {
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
        if m == "tickle" { rot = sin(t * 16) * 8 * max(0, reactUntil - t) / 0.9 }   // a happy wiggle that settles
        let hop = (t - hopAt) / 0.45
        if hop >= 0 && hop < 1 { lift -= sin(hop * .pi) * 16 }
        if m == "spin" { rot = (1 - (reactUntil - t) / 0.9) * 360 }
        if m == "drift" || m == "night" { rot = -80; lift = -58 + sin(t * 1.1) * 6 }
        if m == "angry" {   // three cross hops (squashed on landing), then a stomp
            let p = 3 - (reactUntil - t)
            if p < 1.5 {
                let f = (p / 0.5).truncatingRemainder(dividingBy: 1)
                lift = -sin(f * .pi) * 40; sx = 1 + 0.16 * max(0, 1 - f * 5)
            } else { lift = -abs(sin(t * 9)) * 6; rot = sin(t * 18) * 3 }
        }
        if m == "hmph" { rot = -7 }
        if m == "nap" { lift = 4 + sin(t * 0.7) * 3; rot = 6 }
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
        let felt = self.felt
        // feet
        for x in [98.0, 142.0] as [CGFloat] { let f = A.oval(x, 276, 15, 12); shade.setFill(); f.fill(); line(f, 3) }
        // arms (raised when happy, hugging when cuddled)
        let up = m == "done" || m == "tickle" || m == "stretch"
        for (i, side) in [(0, -1.0), (1, 1.0)] {
            let base = NSPoint(x: i == 0 ? 52 : 188, y: 214)
            let a = up ? CGFloat(side) * (30 + 8 * CGFloat(sin(t * (m == "stretch" ? 2 : 9)))) : m == "cuddle" ? CGFloat(-side) * 20 : CGFloat(side * sin(t * 0.9) * 3)
            let p = A.oval(base.x + CGFloat(side) * 8, 228, 11, 17)
            var at = AffineTransform(translationByX: base.x, byY: base.y); at.rotate(byDegrees: a); at.translate(x: -base.x, y: -base.y)
            p.transform(using: at)
            felt.setFill(); p.fill(); line(p, 3)
        }
        // body: a teardrop
        let b = NSBezierPath()
        b.move(to: A.pt(120, 56))
        b.curve(to: A.pt(196, 212), controlPoint1: A.pt(128, 96), controlPoint2: A.pt(196, 150))
        b.curve(to: A.pt(120, 280), controlPoint1: A.pt(196, 256), controlPoint2: A.pt(162, 280))
        b.curve(to: A.pt(44, 212), controlPoint1: A.pt(78, 280), controlPoint2: A.pt(44, 256))
        b.curve(to: A.pt(120, 56), controlPoint1: A.pt(44, 150), controlPoint2: A.pt(112, 96))
        felt.setFill(); b.fill()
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
        // a slow colour shimmer runs through the curl (one hue cycle in ~30 s)
        let glint = NSColor(hue: CGFloat((t / 30).truncatingRemainder(dividingBy: 1)), saturation: 0.45, brightness: 1, alpha: 1)
        c.lineWidth = 14; c.lineCapStyle = .round; (felt.blended(withFraction: 0.4, of: glint) ?? felt).setStroke(); c.stroke()
        // face
        let surprised = m == "ask" || m == "spin"
        let shut = blink || m == "limit" || m == "cuddle" || m == "drift" || m == "night" || m == "yawn" || m == "stretch" || m == "nap" || m == "hmph"
        let angry = m == "angry"
        let happy = m == "done", wide = m == "tickle"   // a tap opens his sleepy eyes wide, with sparkles
        let drowsy = m == "low"
        let fx = CGFloat(m == "drift" || m == "night" || m == "limit" || m == "nap" ? 0 : m == "hmph" ? -12 : look) + dragX * 0.5   // eyes lead a drag
        let fy: CGFloat = m == "think" ? -6 : 0
        if happy || wide || angry || m == "cuddle" || surprised {   // blush; puffed red cheeks when angry
            (angry ? NSColor(srgbRed: 0.95, green: 0.3, blue: 0.3, alpha: 0.6) : NSColor(srgbRed: 1, green: 0.56, blue: 0.64, alpha: surprised ? 0.35 : 0.55)).setFill()
            let r: CGFloat = angry ? 17 : 14
            A.oval(72 + fx, 232, r, r / 2).fill(); A.oval(168 + fx, 232, r, r / 2).fill()
        }
        for cx in [91.0, 149.0] as [CGFloat] {
            let x = cx + fx, y = 198 + fy
            if surprised {
                let o = A.oval(x, y, 12, 12); NSColor.white.setFill(); o.fill(); line(o, 3)
                Self.ink.setFill(); A.oval(x, y, 6, 6).fill()
            } else if shut || happy {
                let p = NSBezierPath(); p.move(to: A.pt(x - 15, y + (happy ? 3 : 1)))
                p.curve(to: A.pt(x + 15, y + (happy ? 3 : 1)), controlPoint1: A.pt(x, y + (happy ? -12 : 7)), controlPoint2: A.pt(x, y + (happy ? -12 : 7)))
                p.lineCapStyle = .round; line(p, 4)
            } else {
                drawEye(x: x, y: y, open: wide ? 1 : drowsy ? 0.3 : angry ? 0.6 : m == "warn" ? 0.72 : 0.64, big: wide, felt: felt)
            }
            // brows: inner ends up when worried, down hard when angry
            let brow = NSBezierPath(), worry: CGFloat = m == "warn" ? -4 : angry ? 9 : 0
            brow.move(to: A.pt(x - 13, y - 30 + (cx > 120 ? worry : 0))); brow.line(to: A.pt(x + 13, y - 30 + (cx < 120 ? worry : 0)))
            brow.lineCapStyle = .round; brow.lineWidth = angry ? 4 : 2.6; (angry ? Self.ink : NSColor(white: 0.36, alpha: 1)).setStroke(); brow.stroke()
        }
        if surprised { Self.ink.setFill(); A.oval(120 + fx, 218, 4.5, 5.5).fill() }
        else if m == "yawn" {   // a slow round yawn
            let o = max(0, sin(min(1, (3 - (reactUntil - t)) / 3) * .pi))
            let mo = A.oval(120, 220, 7, 3 + 8 * CGFloat(o)); NSColor(srgbRed: 0.45, green: 0.2, blue: 0.25, alpha: 1).setFill(); mo.fill(); line(mo, 2.4)
        }
        else if angry || m == "hmph" {   // a frown; a short sulky line for the hmph
            let w: CGFloat = angry ? 12 : 7, mo = NSBezierPath(); mo.move(to: A.pt(120 - w + fx, 222))
            mo.curve(to: A.pt(120 + w + fx, 222), controlPoint1: A.pt(120 + fx, angry ? 210 : 220), controlPoint2: A.pt(120 + fx, angry ? 210 : 220))
            mo.lineCapStyle = .round; line(mo, 3.4)
        }
        else {
            let mo = NSBezierPath(); mo.move(to: A.pt(112 + fx, 214)); mo.curve(to: A.pt(128 + fx, 214), controlPoint1: A.pt(120 + fx, happy || wide ? 224 : m == "warn" ? 210 : 219), controlPoint2: A.pt(120 + fx, happy || wide ? 224 : m == "warn" ? 210 : 219))
            mo.lineCapStyle = .round; line(mo, 3)
        }
        // signs
        func sign(_ s: String, _ x: CGFloat, _ y: CGFloat, _ c: NSColor, _ size: CGFloat = 40) {
            NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: c]).draw(at: A.pt(x, y))
        }
        if m == "ask" { sign("!", 160, -4, NSColor(srgbRed: 1, green: 0.35, blue: 0.48, alpha: CGFloat(0.6 + 0.4 * sin(t * 6)))) }
        if m == "think" { sign("?", 158, 0, NSColor(srgbRed: 0.62, green: 0.75, blue: 1, alpha: 0.9)) }
        if angry {   // an anger mark that throbs, and a puff of steam
            let k = 1 + 0.15 * CGFloat(sin(t * 10))
            NSColor(srgbRed: 0.95, green: 0.22, blue: 0.22, alpha: 1).setStroke()
            for (dx, dy) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] as [(CGFloat, CGFloat)] {
                let c = NSPoint(x: 176 + dx * 9 * k, y: 70 + dy * 9 * k), v = NSBezierPath()
                v.move(to: NSPoint(x: c.x + dx * 8 * k, y: c.y)); v.curve(to: NSPoint(x: c.x, y: c.y + dy * 8 * k), controlPoint1: c, controlPoint2: c)
                v.lineWidth = 6; v.lineCapStyle = .round; v.stroke()
            }
            let puff = CGFloat((t * 1.5).truncatingRemainder(dividingBy: 1))
            NSColor(white: 1, alpha: 0.7 * (1 - puff)).setFill(); A.oval(60 - 10 * puff, 70 - 30 * puff, 10 + 8 * puff, 8 + 6 * puff).fill()
        }
        if m == "limit" || m == "cuddle" || m == "night" || m == "nap" { sign("z", 168, 70 - CGFloat((t * 14).truncatingRemainder(dividingBy: 22)), NSColor(white: 0.78, alpha: 0.9), 34) }
        if m == "warn" || weather?.hot == true { NSColor(srgbRed: 0.5, green: 0.82, blue: 1, alpha: 0.9).setFill(); A.oval(186, 150 + CGFloat((t * 16).truncatingRemainder(dividingBy: 26)), 6, 7).fill() }
        if m == "done" || wide { for x in [40.0, 200.0] as [CGFloat] { star(x, 150 - CGFloat(sin(t * 3 + Double(x))) * 6, 22 + 5 * CGFloat(sin(t * 5 + Double(x)))) } }
        if m == "done" || m == "cuddle" { sign("♥", 166, 96 - CGFloat((t * 12).truncatingRemainder(dividingBy: 24)), NSColor(srgbRed: 1, green: 0.42, blue: 0.54, alpha: 0.9), 34) }
        if m == "charge" { sign("⚡", 168, 130, NSColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: CGFloat(0.6 + 0.4 * sin(t * 5))), 34) }
    }

    /// A big dark oval eye with one clear white highlight (readable at real size: ~3 × 4 pt),
    /// under his sleepy lid (`open`: 1 = wide awake; `big`: a bigger, happier highlight).
    private func drawEye(x: CGFloat, y: CGFloat, open: CGFloat, big: Bool, felt: NSColor) {
        let A = CastArt.self, rx: CGFloat = 16, ry: CGFloat = 20, cy = y + 2
        NSColor(srgbRed: 0.1, green: 0.11, blue: 0.17, alpha: 1).setFill(); A.oval(x, cy, rx, ry).fill()
        let edge = cy - ry + 2 * ry * (1 - open)   // where the lid ends
        let h: CGFloat = big ? 8 : 6.5
        NSColor.white.setFill(); A.oval(x - 5, max(cy - 7, edge + h + 1), h, h).fill()
        guard open < 1 else { return }
        let lid = NSBezierPath()
        lid.move(to: A.pt(x - rx - 3, cy - ry - 3)); lid.line(to: A.pt(x + rx + 3, cy - ry - 3)); lid.line(to: A.pt(x + rx + 3, edge))
        lid.curve(to: A.pt(x - rx - 3, edge), controlPoint1: A.pt(x + 4, edge + 4), controlPoint2: A.pt(x - 4, edge + 4))
        lid.close(); felt.setFill(); lid.fill()
        let rim = NSBezierPath(); rim.move(to: A.pt(x - rx - 1, edge)); rim.curve(to: A.pt(x + rx + 1, edge), controlPoint1: A.pt(x - 4, edge + 4), controlPoint2: A.pt(x + 4, edge + 4))
        rim.lineWidth = 3.4; rim.lineCapStyle = .round; Self.ink.setStroke(); rim.stroke()
    }

    /// A small four-point sparkle.
    private func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        let p = NSBezierPath(); let q = r * 0.28
        p.move(to: NSPoint(x: x, y: y - r)); p.line(to: NSPoint(x: x + q, y: y - q)); p.line(to: NSPoint(x: x + r, y: y)); p.line(to: NSPoint(x: x + q, y: y + q))
        p.line(to: NSPoint(x: x, y: y + r)); p.line(to: NSPoint(x: x - q, y: y + q)); p.line(to: NSPoint(x: x - r, y: y)); p.line(to: NSPoint(x: x - q, y: y - q)); p.close()
        NSColor(srgbRed: 1, green: 0.93, blue: 0.55, alpha: 0.95).setFill(); p.fill()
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

    /// SF Pro Rounded, semibold, tabular digits: the value's font at `size`.
    static func valueFont(_ size: CGFloat) -> NSFont {
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }
    static let labelFont = NSFont.systemFont(ofSize: 6.5, weight: .semibold)

    /// The value (coloured, rounded) over a small spaced caps label (muted), both on one left edge,
    /// centred as a block in the 30 pt slot. A value too wide shrinks to fit; nothing is cut.
    private func drawLines(_ t: CFTimeInterval) {
        guard !lines.isEmpty else { return }
        let (top, bottom, color) = lines[min(shownLine, lines.count - 1)]
        let a = CGFloat(min(1, (t - lineAt) / 0.25))   // fade over the first 0.25 s of each line
        let x = Self.petWidth + 2, w = bounds.width - x - 0.5
        var vf = Self.valueFont(12)
        let natural = NSAttributedString(string: top, attributes: [.font: vf]).size().width
        if natural > w { vf = Self.valueFont(12 * w / natural) }
        // Baselines at 15.5 and 24.5: cap tops ~7, label bottom 24.5, so the block sits mid-slot.
        NSAttributedString(string: top, attributes: [.font: vf, .foregroundColor: color.withAlphaComponent(a)])
            .draw(at: NSPoint(x: x, y: 15.5 - vf.ascender))
        var lf = Self.labelFont, label = NSAttributedString(string: bottom.uppercased(), attributes: [.font: lf, .kern: 0.7])
        if label.size().width > w { lf = NSFont.systemFont(ofSize: 6.5 * w / label.size().width, weight: .semibold) }   // "to reset"
        NSAttributedString(string: bottom.uppercased(), attributes: [.font: lf, .kern: 0.7, .foregroundColor: NSColor(white: 0.58, alpha: a)])
            .draw(at: NSPoint(x: x + 0.5, y: 24.5 - lf.ascender))
    }
}
