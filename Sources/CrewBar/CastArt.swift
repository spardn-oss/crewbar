import AppKit

/// Smooth vector art for the cast (everyone but Clawd). Each drawing works in its
/// sprite's own grid: x = column, y = row (down), so it lands exactly where the
/// pixel version did and every scene that paints a sprite gets it for free.
struct ArtState {
    var blink: Bool                       // eyes shut (a scene's blink, or the art's own)
    var alt: Bool                         // the scene swapped rows in: a second pose (Pip's wings up)
    var recolor: [Character: NSColor]     // the scene's colour overrides (Mimi's logo colours, red alarms)
}

enum CastArt {
    // MARK: Drawing helpers (grid units)

    static func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
    }
    static func fill(_ c: NSColor, _ p: NSBezierPath) { c.setFill(); p.fill() }
    static func dot(_ c: NSColor, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) { fill(c, oval(cx, cy, r, r)) }
    static func line(_ c: NSColor, _ w: CGFloat, _ pts: [NSPoint], curve: NSPoint? = nil) {
        let p = NSBezierPath()
        p.move(to: pts[0])
        if let k = curve, pts.count == 2 { p.curve(to: pts[1], controlPoint1: k, controlPoint2: k) }
        else { pts.dropFirst().forEach { p.line(to: $0) } }
        p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round
        c.setStroke(); p.stroke()
    }
    static func poly(_ c: NSColor, _ pts: [NSPoint]) {
        let p = NSBezierPath(); p.move(to: pts[0]); pts.dropFirst().forEach { p.line(to: $0) }; p.close(); fill(c, p)
    }
    static func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
    /// A soft light on the top-left of a round body: what makes it read as smooth, not flat.
    static func shine(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) {
        fill(NSColor(white: 1, alpha: 0.18), oval(cx - rx * 0.3, cy - ry * 0.35, rx * 0.45, ry * 0.3))
    }
    /// Big friendly eye: white, dark pupil, a glint; a curved line when shut.
    static func eye(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, shut: Bool, white: Bool = true) {
        if shut { line(ink, r * 0.45, [pt(cx - r, cy), pt(cx + r, cy)], curve: pt(cx, cy + r * 0.7)); return }
        if white { dot(.white, cx, cy, r) }
        dot(ink, cx + r * 0.1, cy + r * 0.1, white ? r * 0.62 : r)
        dot(.white, cx - r * 0.12, cy - r * 0.2, r * 0.22)
    }
    /// The art's own blink (every ~3.4 s, each character on its own beat).
    static func blinking(_ s: ArtState, beat: Double) -> Bool {
        s.blink || (CACurrentMediaTime() + beat).truncatingRemainder(dividingBy: 3.4) < 0.13
    }

    static func c(_ hex: String) -> NSColor { NSColor(hex: hex) ?? .white }
    static let ink = c("#16161a")

    // MARK: The cast

    /// Mochi: a round cream cat (video). Faces right.
    static func mochi(_ s: ArtState) {
        let fur = c("#f3e3c7"), deep = c("#d9c2a0"), pink = c("#ff9fae")
        line(deep, 1, [pt(8.8, 7.6), pt(11.2, 4.6)], curve: pt(11.6, 7.4))           // tail
        fill(fur, oval(6, 6.3, 3.9, 2.6))                                             // body
        poly(fur, [pt(3.2, 2.6), pt(3.0, -0.2), pt(5.3, 1.3)]); poly(fur, [pt(8.8, 2.6), pt(9.0, -0.2), pt(6.7, 1.3)])
        poly(pink, [pt(3.5, 1.9), pt(3.4, 0.6), pt(4.6, 1.4)]); poly(pink, [pt(8.5, 1.9), pt(8.6, 0.6), pt(7.4, 1.4)])
        fill(fur, oval(6, 3.4, 3.1, 2.6))                                             // head
        shine(6, 3.4, 3.1, 2.6)
        let shut = blinking(s, beat: 0)
        eye(4.7, 3.3, 0.72, shut: shut); eye(7.3, 3.3, 0.72, shut: shut)
        poly(pink, [pt(5.6, 4.4), pt(6.4, 4.4), pt(6, 4.9)])
        fill(deep, oval(4.6, 8.4, 0.9, 0.5)); fill(deep, oval(7.4, 8.4, 0.9, 0.5))   // paws
    }

    /// Mochi asleep, curled into a loaf with her tail around her.
    static func mochiAsleep(_ s: ArtState) {
        let fur = c("#f3e3c7"), deep = c("#d9c2a0")
        fill(fur, oval(7, 3.6, 5.6, 2.2))
        line(deep, 0.9, [pt(12.2, 4.4), pt(5, 5.4)], curve: pt(10, 6.6))
        poly(fur, [pt(2.2, 1.6), pt(2.2, -0.4), pt(3.9, 0.9)]); poly(fur, [pt(5.4, 1.4), pt(5.8, -0.4), pt(3.9, 0.9)])
        fill(fur, oval(3.8, 2.6, 2.3, 1.9)); shine(7, 3.6, 5.6, 2.2)
        eye(3.0, 2.6, 0.55, shut: true); eye(4.7, 2.6, 0.55, shut: true)
    }

    /// Benny the beaver (Excel, Sheets): brown, buck teeth, flat tail.
    static func benny(_ s: ArtState) {
        let fur = c("#a8764d"), belly = c("#e2c29b"), dark = c("#6b4a2f")
        fill(dark, oval(1.6, 7.4, 1.8, 0.9))                                          // tail
        fill(fur, oval(6, 6, 3.5, 2.9)); fill(belly, oval(6, 6.6, 2.1, 2.1))
        dot(fur, 3.6, 1.0, 0.85); dot(fur, 8.4, 1.0, 0.85)                            // ears
        fill(fur, oval(6, 3.1, 2.9, 2.5)); shine(6, 3.1, 2.9, 2.5)
        let shut = blinking(s, beat: 1.1)
        eye(4.8, 2.8, 0.7, shut: shut); eye(7.2, 2.8, 0.7, shut: shut)
        fill(belly, oval(6, 4.3, 1.3, 0.85)); dot(c("#3a2414"), 6, 3.85, 0.4)
        fill(.white, NSBezierPath(roundedRect: NSRect(x: 5.55, y: 4.75, width: 0.9, height: 0.8), xRadius: 0.2, yRadius: 0.2))
        fill(dark, oval(4.4, 8.6, 0.9, 0.45)); fill(dark, oval(7.6, 8.6, 0.9, 0.45))
    }

    /// Pip the puffin courier (Outlook, Gmail): navy and white, orange beak, a satchel.
    static func pip(_ s: ArtState) {
        let navy = c("#1f2533"), white = c("#f4f4f6"), beak = c("#ff7a2f"), bag = c("#64d2ff")
        fill(navy, oval(5.4, 5.6, 3.2, 3.1)); fill(white, oval(6.1, 6.2, 1.9, 2.3))
        // wing: folded, or up while flapping
        if s.alt { fill(c("#2c3446"), oval(2.6, 3.4, 1.0, 2.0)) } else { fill(c("#2c3446"), oval(3.3, 5.8, 1.1, 2.0)) }
        fill(navy, oval(6, 2.6, 2.4, 2.2)); fill(white, oval(6.8, 2.8, 1.6, 1.4)); shine(6, 2.6, 2.4, 2.2)
        eye(7.0, 2.5, 0.5, shut: blinking(s, beat: 2.3), white: false)
        poly(beak, [pt(8.1, 2.1), pt(10.4, 3.0), pt(8.1, 3.8)]); line(c("#ffb347"), 0.25, [pt(8.4, 3.0), pt(9.8, 3.0)])
        fill(bag, NSBezierPath(roundedRect: NSRect(x: 2.6, y: 5.6, width: 2.4, height: 1.7), xRadius: 0.4, yRadius: 0.4))
        line(.white, 0.25, [pt(2.8, 5.8), pt(3.8, 6.6), pt(4.8, 5.8)])
        line(beak, 0.55, [pt(4.6, 8.4), pt(4.6, 9)]); line(beak, 0.55, [pt(6.6, 8.4), pt(6.6, 9)])
    }

    /// Kiki the parrot (WhatsApp): red head, green body, yellow belly, curved beak.
    static func kiki(_ s: ArtState) {
        let green = c("#34c759"), dgreen = c("#1f9e4a"), red = c("#ff453a"), yellow = c("#ffd60a")
        line(dgreen, 0.9, [pt(4.2, 7.6), pt(3.2, 9)])                                 // tail
        fill(green, oval(5.2, 5.8, 2.8, 2.9)); fill(yellow, oval(4.9, 6.4, 1.6, 1.9))
        fill(dgreen, oval(3.4, 5.6, 1.0, 1.8))
        fill(red, oval(5.6, 2.6, 2.3, 2.2)); poly(red, [pt(4.2, 1.0), pt(4.6, -0.4), pt(5.6, 0.6)])
        shine(5.6, 2.6, 2.3, 2.2)
        eye(6.4, 2.3, 0.85, shut: blinking(s, beat: 0.6))
        let beak = NSBezierPath(); beak.move(to: pt(7.5, 1.9)); beak.curve(to: pt(8.4, 4.2), controlPoint1: pt(9.3, 2.0), controlPoint2: pt(9.2, 3.6))
        beak.line(to: pt(7.6, 3.4)); beak.close(); fill(c("#3a3a3c"), beak)
    }

    /// Bao the panda (Teams, focus): round, black ears and eye patches.
    static func bao(_ s: ArtState) {
        let w = c("#fafafa"), k = c("#1c1c1e")
        dot(k, 2.2, 1.0, 1.0); dot(k, 9.8, 1.0, 1.0)
        fill(w, oval(6, 7.2, 3.7, 1.9))
        fill(k, oval(2.4, 6.9, 0.9, 1.2)); fill(k, oval(9.6, 6.9, 0.9, 1.2))
        fill(w, oval(6, 3.5, 3.4, 3.0)); shine(6, 3.5, 3.4, 3.0)
        for (x, a) in [(4.5, -0.35), (7.5, 0.35)] as [(CGFloat, CGFloat)] {
            let patch = oval(0, 0, 0.95, 1.2)
            var tr = AffineTransform(translationByX: x, byY: 3.5); tr.rotate(byRadians: a); patch.transform(using: tr)
            fill(k, patch)
        }
        let shut = blinking(s, beat: 1.7)
        if shut { line(.white, 0.3, [pt(4.1, 3.5), pt(4.9, 3.5)]); line(.white, 0.3, [pt(7.1, 3.5), pt(7.9, 3.5)]) }
        else { dot(.white, 4.6, 3.3, 0.38); dot(.white, 7.4, 3.3, 0.38) }
        fill(k, oval(6, 5.0, 0.6, 0.4))
        fill(k, oval(3.6, 8.7, 0.9, 0.45)); fill(k, oval(8.4, 8.7, 0.9, 0.45))
    }

    /// Zip the firefly (battery, CPU): navy head, big eyes, a glowing tail.
    /// Red when the scene raises an alarm (low battery, hot).
    static func zip(_ s: ArtState) {
        let navy = c("#1f2a44")
        let alarm = s.recolor["H"] != nil || s.recolor["A"] != nil
        let pulse = 0.65 + 0.35 * sin(CACurrentMediaTime() * 3)
        let glow = alarm ? c("#ff5a4f") : c("#c8ff4d")
        fill(NSColor(srgbRed: 0.82, green: 0.91, blue: 1, alpha: 0.5), oval(3.6, 3.4, 1.8, 1.0))
        fill(NSColor(srgbRed: 0.82, green: 0.91, blue: 1, alpha: 0.5), oval(8.4, 3.4, 1.8, 1.0))
        fill(glow.withAlphaComponent(0.22 * pulse), oval(6, 6.8, 3.0, 2.6))
        fill(glow.withAlphaComponent(0.6 + 0.4 * pulse), oval(6, 6.8, 2.1, 1.9))
        line(navy, 0.3, [pt(5.2, 1.6), pt(4.0, 0.2)]); line(navy, 0.3, [pt(6.8, 1.6), pt(8.0, 0.2)])
        let tip = s.recolor["A"] ?? glow
        dot(tip, 4.0, 0.2, 0.4); dot(tip, 8.0, 0.2, 0.4)
        fill(navy, oval(6, 3.4, 2.3, 2.0)); shine(6, 3.4, 2.3, 2.0)
        let shut = blinking(s, beat: 2.9)
        eye(5.1, 3.4, 0.7, shut: shut); eye(6.9, 3.4, 0.7, shut: shut)
    }

    /// Moe the mole mechanic (System Settings): hard hat and a hi-vis vest (`vest` colour).
    static func moe(vest: NSColor) -> (ArtState) -> Void {
        { s in
            let fur = c("#8d8079"), hat = c("#ffc83d"), nose = c("#ff9fb2")
            fill(fur, oval(6, 6.4, 3.4, 2.6))
            fill(vest, oval(6, 6.9, 2.9, 2.0)); line(.white, 0.35, [pt(3.6, 6.8), pt(8.4, 6.8)])
            fill(fur, oval(6, 3.4, 2.6, 2.3)); shine(6, 3.4, 2.6, 2.3)
            let dome = NSBezierPath(); dome.appendArc(withCenter: pt(6, 2.4), radius: 2.5, startAngle: 180, endAngle: 0, clockwise: false)
            dome.close(); fill(hat, dome)
            fill(c("#ffb000"), NSBezierPath(roundedRect: NSRect(x: 3.0, y: 2.1, width: 6.0, height: 0.6), xRadius: 0.3, yRadius: 0.3))
            let shut = blinking(s, beat: 0.9)
            eye(5.1, 3.6, 0.42, shut: shut, white: false); eye(6.9, 3.6, 0.42, shut: shut, white: false)
            fill(nose, oval(6, 4.6, 0.75, 0.5))
            fill(c("#f2e6df"), oval(3.6, 8.6, 0.9, 0.4)); fill(c("#f2e6df"), oval(8.4, 8.6, 0.9, 0.4))
        }
    }

    /// Flo the flamingo (Instagram), on one leg.
    static func flo(_ s: ArtState) {
        let pink = c("#ff7aa8"), deep = c("#e0558c")
        line(deep, 0.35, [pt(4.4, 7.4), pt(4.4, 9)])
        fill(pink, oval(4.4, 6.3, 2.6, 1.5)); fill(deep, oval(3.6, 6.2, 1.4, 0.8))
        line(pink, 0.9, [pt(5.8, 5.6), pt(5.2, 2.0)], curve: pt(7.4, 3.6))
        fill(pink, oval(5.4, 1.6, 1.2, 1.1)); shine(5.4, 1.6, 1.2, 1.1)
        eye(5.7, 1.4, 0.35, shut: blinking(s, beat: 1.4), white: false)
        let beak = NSBezierPath(); beak.move(to: pt(6.3, 1.0)); beak.curve(to: pt(7.4, 2.9), controlPoint1: pt(7.6, 1.2), controlPoint2: pt(7.8, 2.2))
        beak.line(to: pt(6.4, 2.0)); beak.close(); fill(ink, beak)
    }

    /// Mimi the chameleon (every other app): body takes the app's colours ("G" body, "S" spots).
    static func mimi(_ s: ArtState) {
        let body = s.recolor["G"] ?? c("#5dd17a"), spot = s.recolor["S"] ?? c("#2e8b57")
        line(body, 0.9, [pt(9.6, 4.8), pt(12.6, 5.2)], curve: pt(11.4, 6.8))
        dot(body, 12.6, 4.6, 0.7)
        fill(body, oval(6.6, 4.0, 4.0, 2.0))
        for x in [5.0, 6.8, 8.6] as [CGFloat] { dot(spot, x, 3.3, 0.45) }
        fill(body, oval(3.0, 2.8, 2.4, 1.9)); shine(5, 3.2, 5, 2.2)
        poly(body, [pt(1.6, 1.4), pt(3.2, 0.0), pt(4.4, 1.2)])
        eye(2.8, 2.4, 0.95, shut: blinking(s, beat: 2.0))
        line(ink, 0.25, [pt(0.9, 3.6), pt(2.4, 3.9)])
        fill(spot, oval(4.6, 6.2, 0.7, 0.5)); fill(spot, oval(8.6, 6.2, 0.7, 0.5))
    }
}
