import AppKit

/// The cast's props, drawn smooth in grid cells (like CastArt), so scenes place them
/// where the old pixel props stood.
enum Props {
    typealias A = CastArt
    private static func rr(_ c: NSColor, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
        A.fill(c, NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r))
    }

    /// A striped popcorn tub at (x, y) top-left, 4 wide, kernels on top.
    static func popcorn(_ x: CGFloat, _ y: CGFloat) {
        let tub = NSBezierPath(); tub.move(to: A.pt(x, y + 1)); tub.line(to: A.pt(x + 4, y + 1))
        tub.line(to: A.pt(x + 3.5, y + 5.6)); tub.line(to: A.pt(x + 0.5, y + 5.6)); tub.close()
        A.fill(A.c("#ff4d5a"), tub)
        NSGraphicsContext.saveGraphicsState(); tub.addClip()
        for k in 0..<3 { A.fill(.white, NSBezierPath(rect: NSRect(x: x + 0.5 + CGFloat(k) * 1.3, y: y, width: 0.6, height: 6))) }
        NSGraphicsContext.restoreGraphicsState()
        for (dx, dy) in [(0.6, 0.7), (1.6, 0.3), (2.6, 0.5), (3.5, 0.8), (1.1, 1.0), (2.2, 0.9)] as [(CGFloat, CGFloat)] {
            A.dot(dx.truncatingRemainder(dividingBy: 2) < 1 ? A.c("#fff2c4") : A.c("#ffe08a"), x + dx, y + dy, 0.6)
        }
    }
    static func kernel(_ x: CGFloat, _ y: CGFloat) { A.dot(A.c("#fff2c4"), x, y, 0.55) }

    /// A crescent moon centred at (x, y).
    static func moon(_ x: CGFloat, _ y: CGFloat) {
        let m = A.oval(x, y, 1.8, 1.8); m.append(A.oval(x + 0.9, y - 0.5, 1.6, 1.6).reversed)
        A.fill(A.c("#f3e3a6"), m)
    }
    /// A soft "z" (size in cells) fading out.
    static func zee(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, alpha: CGFloat) {
        A.line(NSColor(white: 0.92, alpha: alpha), size * 0.22, [A.pt(x, y), A.pt(x + size, y), A.pt(x, y + size), A.pt(x + size, y + size)])
    }

    /// A small spreadsheet: green header, 3 rows of cells; `lit` (0..<12) glows.
    static func sheet(_ x: CGFloat, _ y: CGFloat, lit: Int) {
        rr(NSColor(white: 0.9, alpha: 1), x, y, 6, 5.6, 0.6)
        rr(A.c("#1f7a4d"), x, y, 6, 1.3, 0.6)
        A.fill(A.c("#1f7a4d"), NSBezierPath(rect: NSRect(x: x, y: y + 0.7, width: 6, height: 0.6)))
        for i in 0..<12 {
            let cx = x + 0.35 + CGFloat(i % 4) * 1.35, cy = y + 1.7 + CGFloat(i / 4) * 1.3
            rr(i == lit ? A.c("#7fdc7f") : .white, cx, cy, 1.15, 1.05, 0.25)
        }
    }

    /// An envelope at (x, y), 5 × 3.6.
    static func envelope(_ x: CGFloat, _ y: CGFloat) {
        rr(.white, x, y, 5, 3.6, 0.5)
        A.line(NSColor(white: 0.6, alpha: 1), 0.3, [A.pt(x + 0.3, y + 0.4), A.pt(x + 2.5, y + 2.0), A.pt(x + 4.7, y + 0.4)])
        A.dot(A.c("#ff453a"), x + 2.5, y + 2.0, 0.45)
    }

    /// A chat bubble at (x, y), 7 × 3, with typing dots; `on` is the lit dot.
    static func bubble(_ x: CGFloat, _ y: CGFloat, on: Int, color: NSColor) {
        rr(color, x, y, 7, 3, 1.5)
        A.poly(color, [A.pt(x + 0.8, y + 2.4), A.pt(x - 0.4, y + 3.8), A.pt(x + 2.0, y + 2.8)])
        for i in 0..<3 { A.dot(i == on ? .white : NSColor(white: 1, alpha: 0.55), x + 1.8 + CGFloat(i) * 1.7, y + 1.5 - (i == on ? 0.3 : 0), 0.5) }
    }

    /// A headset over a head centred at cx, band top at y, ear cups `span` apart.
    static func headset(_ cx: CGFloat, _ y: CGFloat, span: CGFloat, mic: Bool, color: NSColor) {
        let band = NSBezierPath(); band.appendArc(withCenter: A.pt(cx, y + span * 0.55), radius: span * 0.55, startAngle: 180, endAngle: 0, clockwise: false)
        band.lineWidth = 0.6; NSColor(white: 0.75, alpha: 1).setStroke(); band.stroke()
        rr(NSColor(white: 0.3, alpha: 1), cx - span * 0.55 - 0.7, y + span * 0.45, 1.4, 2.2, 0.6)
        rr(NSColor(white: 0.3, alpha: 1), cx + span * 0.55 - 0.7, y + span * 0.45, 1.4, 2.2, 0.6)
        if mic {
            A.line(NSColor(white: 0.7, alpha: 1), 0.35, [A.pt(cx + span * 0.55, y + span * 0.55 + 2.2), A.pt(cx + span * 0.25, y + span * 0.55 + 4.2)], curve: A.pt(cx + span * 0.6, y + span * 0.55 + 4))
            A.dot(color, cx + span * 0.25, y + span * 0.55 + 4.2, 0.55)
        }
    }

    /// Rounded sound bars (heights in cells) from (x, bottom).
    static func soundBars(_ x: CGFloat, _ bottom: CGFloat, _ heights: [CGFloat], color: NSColor) {
        for (i, h) in heights.enumerated() { rr(color, x + CGFloat(i) * 1.5, bottom - h, 0.9, h, 0.45) }
    }

    /// A raised hand (palm centred at x, y).
    static func hand(_ x: CGFloat, _ y: CGFloat) {
        let skin = A.c("#ffd166")
        rr(skin, x - 1.1, y - 0.6, 2.2, 2.4, 0.9)
        for k in 0..<4 { rr(skin, x - 1.05 + CGFloat(k) * 0.58, y - 2.0 + (k == 0 || k == 3 ? 0.4 : 0), 0.5, 1.8, 0.25) }
        rr(skin, x - 0.35, y + 1.6, 0.7, 2.6, 0.3)
    }

    /// A laptop on a call: screen at (x, y) 12 × 7, three tiles, the `speaking` one bright.
    static func laptop(_ x: CGFloat, _ y: CGFloat, speaking: Int, tiles: [NSColor]) {
        rr(NSColor(white: 0.26, alpha: 1), x, y, 12, 7, 0.8)
        for (i, c) in tiles.enumerated() {
            rr(c.withAlphaComponent(i == speaking ? 1 : 0.5), x + 1 + CGFloat(i) * 3.5, y + 1, 3, 5, 0.6)
            A.dot(NSColor(white: 1, alpha: i == speaking ? 0.9 : 0.5), x + 2.5 + CGFloat(i) * 3.5, y + 2.8, 0.6)
        }
        rr(NSColor(white: 0.7, alpha: 1), x - 1, y + 7, 14, 0.9, 0.45)
    }

    /// A hammer: handle from (x, y) at `angle` radians, steel head at the end.
    static func hammer(_ x: CGFloat, _ y: CGFloat, angle: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform(); t.translateX(by: x, yBy: y); t.rotate(byRadians: angle); t.concat()
        rr(A.c("#8a5a2b"), -0.3, -4, 0.6, 4, 0.3)
        rr(NSColor(white: 0.7, alpha: 1), -1.2, -4.6, 2.4, 1.1, 0.35)
        NSGraphicsContext.restoreGraphicsState()
    }
    static func spark(_ x: CGFloat, _ y: CGFloat, _ c: NSColor) {
        A.poly(c, [A.pt(x, y - 0.7), A.pt(x + 0.2, y - 0.2), A.pt(x + 0.7, y), A.pt(x + 0.2, y + 0.2), A.pt(x, y + 0.7), A.pt(x - 0.2, y + 0.2), A.pt(x - 0.7, y), A.pt(x - 0.2, y - 0.2)])
    }
    /// A wrench from (x, y) pointing left, 3 long.
    static func wrench(_ x: CGFloat, _ y: CGFloat) {
        rr(NSColor(white: 0.7, alpha: 1), x - 3, y - 0.3, 3, 0.6, 0.3)
        let jaw = A.oval(x - 3.2, y, 0.8, 0.8); jaw.append(A.oval(x - 3.6, y, 0.45, 0.35).reversed)
        A.fill(NSColor(white: 0.7, alpha: 1), jaw)
    }
    /// A crane arm from x0 to x1 at y, hook at hx swinging down `drop` cells.
    static func crane(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, hook hx: CGFloat, drop: CGFloat) {
        rr(A.c("#ffc83d"), x0, y, x1 - x0, 0.9, 0.45)
        A.line(NSColor(white: 0.55, alpha: 1), 0.2, [A.pt(hx, y + 0.9), A.pt(hx, y + drop)])
        let hook = NSBezierPath(); hook.appendArc(withCenter: A.pt(hx - 0.5, y + drop + 0.2), radius: 0.6, startAngle: 0, endAngle: 180, clockwise: false)
        hook.lineWidth = 0.35; NSColor(white: 0.75, alpha: 1).setStroke(); hook.stroke()
    }
    /// A traffic cone standing at (cx, bottom), 4 tall.
    static func cone(_ cx: CGFloat, _ bottom: CGFloat) {
        A.poly(A.c("#ff7a1a"), [A.pt(cx - 0.5, bottom - 4), A.pt(cx + 0.5, bottom - 4), A.pt(cx + 1.7, bottom - 0.5), A.pt(cx - 1.7, bottom - 0.5)])
        A.poly(.white, [A.pt(cx - 1.05, bottom - 2.3), A.pt(cx + 1.05, bottom - 2.3), A.pt(cx + 1.3, bottom - 1.6), A.pt(cx - 1.3, bottom - 1.6)])
        rr(A.c("#e0651a"), cx - 2.2, bottom - 0.7, 4.4, 0.8, 0.3)
    }
    /// A camera at (x, y), 6 × 4, lens blue; `flash` 0...1 lights the flash.
    static func camera(_ x: CGFloat, _ y: CGFloat, flash: CGFloat) {
        rr(NSColor(white: 0.2, alpha: 1), x, y + 0.8, 6, 4, 0.8)
        rr(NSColor(white: 0.2, alpha: 1), x + 0.8, y, 2, 1.2, 0.4)
        A.dot(NSColor(white: 0.08, alpha: 1), x + 3, y + 2.8, 1.5); A.dot(A.c("#7fc8f0"), x + 3, y + 2.8, 1.05)
        A.dot(NSColor(white: 1, alpha: 0.7), x + 2.6, y + 2.4, 0.3)
        if flash > 0 { A.dot(NSColor(white: 1, alpha: flash), x + 5.4, y + 0.4, 1.6) }
    }
    /// A heart centred at (x, y), `s` cells wide.
    static func heart(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: NSColor) {
        let p = NSBezierPath()
        p.move(to: A.pt(x, y + s * 0.45))
        p.curve(to: A.pt(x - s * 0.5, y - s * 0.1), controlPoint1: A.pt(x - s * 0.15, y + s * 0.25), controlPoint2: A.pt(x - s * 0.5, y + s * 0.15))
        p.curve(to: A.pt(x, y - s * 0.2), controlPoint1: A.pt(x - s * 0.5, y - s * 0.45), controlPoint2: A.pt(x - s * 0.05, y - s * 0.45))
        p.curve(to: A.pt(x + s * 0.5, y - s * 0.1), controlPoint1: A.pt(x + s * 0.05, y - s * 0.45), controlPoint2: A.pt(x + s * 0.5, y - s * 0.45))
        p.curve(to: A.pt(x, y + s * 0.45), controlPoint1: A.pt(x + s * 0.5, y + s * 0.15), controlPoint2: A.pt(x + s * 0.15, y + s * 0.25))
        A.fill(c, p)
    }
    /// Mimi's sign: a post at px and a dark rounded board from (x, y), `n` cells square inside.
    static func sign(post: CGFloat, _ x: CGFloat, _ y: CGFloat, _ n: CGFloat) {
        rr(A.c("#8a5a2b"), post, y + 2, 0.8, n, 0.4)
        rr(NSColor(white: 0.17, alpha: 1), x, y, n + 2, n + 2, 1.2)
    }
    /// A tomato timer at (x, y), 4 wide; `left` 0...1 of it still red.
    static func tomato(_ x: CGFloat, _ y: CGFloat, left: CGFloat) {
        let body = A.oval(x + 2, y + 2.6, 2.1, 1.9)
        A.fill(A.c("#521a14"), body)
        NSGraphicsContext.saveGraphicsState(); body.addClip()
        A.fill(A.c("#ff453a"), NSBezierPath(rect: NSRect(x: x, y: y + 0.7 + 3.8 * (1 - left), width: 4.2, height: 3.8 * left)))
        NSGraphicsContext.restoreGraphicsState()
        A.fill(A.c("#4caf50"), A.oval(x + 2, y + 0.8, 1.1, 0.45)); A.line(A.c("#4caf50"), 0.3, [A.pt(x + 2, y + 0.8), A.pt(x + 2.2, y - 0.1)])
    }
    /// A chai cup at (x, y), 4 × 3.6, with a handle and steam swaying by `sway`.
    static func chai(_ x: CGFloat, _ y: CGFloat, sway: CGFloat) {
        let cup = A.c("#f3efe7")
        let handle = A.oval(x + 4, y + 2.3, 0.9, 0.9); handle.lineWidth = 0.45; cup.setStroke(); handle.stroke()
        let c = NSBezierPath(); c.move(to: A.pt(x, y + 0.6)); c.line(to: A.pt(x + 4.2, y + 0.6))
        c.curve(to: A.pt(x + 2.1, y + 3.8), controlPoint1: A.pt(x + 4.2, y + 3.2), controlPoint2: A.pt(x + 3.4, y + 3.8))
        c.curve(to: A.pt(x, y + 0.6), controlPoint1: A.pt(x + 0.8, y + 3.8), controlPoint2: A.pt(x, y + 3.2)); A.fill(cup, c)
        A.fill(A.c("#c98c52"), A.oval(x + 2.1, y + 0.7, 2.0, 0.35))
        for k in 0..<2 {
            let sx = x + 1.4 + CGFloat(k) * 1.4
            A.line(NSColor(white: 0.85, alpha: 0.8), 0.3, [A.pt(sx, y - 0.2), A.pt(sx + (k == 0 ? sway : -sway), y - 2.4)], curve: A.pt(sx + 0.8, y - 1.3))
        }
    }
}
