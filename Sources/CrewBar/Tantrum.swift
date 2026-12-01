import AppKit

/// A tantrum across the whole bar: drawn on a see-through layer over the buttons, which it
/// shakes, lifts and drags for show. Touches pass straight through, so the buttons still work.
/// Each character has its own: Clawd fires rockets, Bao's bucket brings a tsunami, and so on.
final class TantrumView: NSView {
    enum Kind: CaseIterable { case rockets, tsunami, glitch, scratch, feathers, scream, dive, wreck, flash, tongue }

    /// Any tantrum but the last one, so taps keep surprising you (rockets, then a tsunami, then…).
    static func random(after last: Kind?) -> Kind {
        Kind.allCases.filter { $0 != last }.randomElement() ?? .rockets
    }

    static func kind(for m: ClawdView.Mood) -> Kind {
        switch m {
        case .focus, .focusBreak, .calling: return .tsunami
        case .lowBattery, .charging, .hot: return .glitch
        case .watching, .night: return .scratch
        case .spreadsheet: return .feathers
        case .chatting, .meeting: return .scream
        case .mailing: return .dive
        case .building: return .wreck
        case .posing: return .flash
        case .wearing: return .tongue
        default: return .rockets      // Clawd
        }
    }

    /// The views it may move: the visible row's buttons.
    var targets: () -> [NSView] = { [] }
    private(set) var kind: Kind = .rockets
    private var started: CFTimeInterval = 0
    private var timer: Timer?
    private var moved: [NSView] = []
    private var parts: [Part] = []
    private var marks: [(x: CGFloat, a: CGFloat)] = []
    private var exploded = Set<Int>()
    private var shakeUntil: CFTimeInterval = 0
    private struct Part { var x, y, vx, vy, g, life: CGFloat; var color: NSColor; var feather = false }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    var isRunning: Bool { timer != nil }

    func start(_ k: Kind) {
        stop()
        kind = k; started = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        for v in moved { v.layer?.setAffineTransform(.identity); v.alphaValue = 1 }
        moved = []; parts = []; marks = []; exploded = []
        needsDisplay = true
    }

    deinit { timer?.invalidate() }

    private var q: CGFloat { CGFloat(CACurrentMediaTime() - started) }
    private static let red = NSColor(srgbRed: 0.89, green: 0.29, blue: 0.29, alpha: 1)
    private static let orange = NSColor(srgbRed: 1, green: 0.42, blue: 0.0, alpha: 1)
    private static let yellow = NSColor(srgbRed: 1, green: 0.82, blue: 0.25, alpha: 1)
    private static let cyan = NSColor(srgbRed: 0.43, green: 0.89, blue: 1, alpha: 1)

    private func tick() {
        guard q < CGFloat(ClawdView.tantrumLength) else { stop(); return }
        let dt: CGFloat = 1.0 / 30.0
        for i in parts.indices {
            parts[i].vy += parts[i].g * dt
            parts[i].x += parts[i].vx * dt; parts[i].y += parts[i].vy * dt
            parts[i].life -= dt * (parts[i].feather ? 0.35 : 1.1)
        }
        parts.removeAll { $0.life <= 0 || $0.y > 40 }
        for i in marks.indices { marks[i].a *= 0.985 }
        marks.removeAll { $0.a < 0.05 }
        spawn()
        moveButtons()
        needsDisplay = true
    }

    private func burst(_ x: CGFloat, _ y: CGFloat, _ n: Int, _ colors: [NSColor], speed: CGFloat = 90) {
        for k in 0..<n {
            let a = CGFloat.random(in: 0...(2 * .pi)), s = CGFloat.random(in: 15...speed)
            parts.append(Part(x: x, y: y, vx: cos(a) * s, vy: sin(a) * s - 25, g: 70, life: 1, color: colors[k % colors.count]))
        }
    }

    // MARK: Positions shared by drawing and button moves

    private func rocket(_ r: Int) -> (x: CGFloat, y: CGFloat, flying: Bool, age: CGFloat) {
        let qq = q - 0.3 - CGFloat(r) * 0.75
        let y = 7 + CGFloat(r % 3) * 7
        return (-20 + max(0, qq) / 0.9 * (bounds.width - 8), y, qq > 0 && qq < 0.9, qq - 0.9)
    }
    private var waveX: CGFloat { (q - 0.5) * 200 }
    private var catX: CGFloat { q < 2.2 ? q / 2.2 * (bounds.width + 30) - 20 : bounds.width + 10 - (q - 2.4) / 2 * (bounds.width + 30) }
    private var pipTarget: (i: Int, ph: CGFloat) { (Int(q / 0.55), (q / 0.55).truncatingRemainder(dividingBy: 1)) }
    private var ballX: CGFloat { bounds.width / 2 + sin(q * 2.2 - .pi / 2) * (bounds.width / 2 - 10) }
    private var tongue: (i: Int, ph: CGFloat) { (Int(q / 1.6), (q / 1.6).truncatingRemainder(dividingBy: 1)) }

    private func spawn() {
        switch kind {
        case .rockets:
            for r in 0..<4 {
                let p = rocket(r)
                if p.flying { parts.append(Part(x: p.x - 14, y: p.y + 3, vx: -15, vy: .random(in: -6...6), g: 0, life: 0.5, color: NSColor(white: 0.55, alpha: 1))) }
                if p.age > 0 && !exploded.contains(r) {
                    exploded.insert(r)
                    burst(bounds.width - 14, p.y + 3, 45, [Self.yellow, Self.orange, Self.red, .white], speed: 130)
                    shakeUntil = CACurrentMediaTime() + 0.5
                }
            }
        case .feathers:
            if q < 4 {
                for _ in 0..<2 {
                    parts.append(Part(x: -5, y: .random(in: 2...26), vx: .random(in: 60...170), vy: .random(in: -12...8), g: 6, life: 1,
                                      color: Bool.random() ? NSColor(srgbRed: 0.23, green: 0.56, blue: 0.35, alpha: 1)
                                                           : NSColor(srgbRed: 0.66, green: 0.84, blue: 0.71, alpha: 1), feather: true))
                }
            }
        case .scratch:
            if Int(q * 30) % 5 == 0, catX > 0, catX < bounds.width { marks.append((catX + 6, 0.9)) }
        case .dive:
            let n = max(1, targets().count), d = pipTarget
            if d.ph > 0.47 && d.ph < 0.53, let v = targets()[safe: d.i % n] {
                burst(convert(v.bounds, from: v).midX, 6, 8, [.white, NSColor(white: 0.75, alpha: 1)], speed: 50)
            }
        case .wreck:
            if Int(q * 30) % 4 == 0 { burst(ballX, 22, 2, [NSColor(srgbRed: 0.63, green: 0.5, blue: 0.38, alpha: 1)], speed: 40) }
        case .tsunami where Int(q * 30) % 2 == 0 && waveX < bounds.width + 20:
            parts.append(Part(x: waveX, y: .random(in: 4...12), vx: .random(in: 10...40), vy: -20, g: 60, life: 0.6, color: .white))
        default: break
        }
    }

    /// How each button moves this frame: (dx, dy, alpha), by where it sits on the bar.
    private func moveButtons() {
        let views = targets()
        let shake: CGFloat = CACurrentMediaTime() < shakeUntil ? 4 : 0
        for (i, v) in views.enumerated() {
            let cx = convert(v.bounds, from: v).midX
            var dx: CGFloat = 0, dy: CGFloat = 0, a: CGFloat = 1
            switch kind {
            case .rockets:
                for r in 0..<4 { let p = rocket(r); if p.flying && abs(p.x - cx) < 18 { dy = 3 } }
            case .tsunami:
                if cx < waveX && cx > waveX - 220 && q < 4.2 { dy = 5 + sin(q * 7 + cx * 0.05) * 2.5; dx = 3 }
            case .glitch:
                dx = .random(in: -3...3); a = Int.random(in: 0..<6) == 0 ? 0.25 : 1
            case .scratch:
                let d = abs(cx - catX); if d < 32 { dx = (cx > catX ? 1 : -1) * 6 * (1 - d / 32); dy = .random(in: -2...2) }
            case .feathers:
                let fx = (q * 160).truncatingRemainder(dividingBy: bounds.width); if abs(cx - fx) < 30 { dy = .random(in: -2.5...2.5) }
            case .scream:
                dx = 2.5 + sin(q * 30 + CGFloat(i)) * 2.5; dy = .random(in: -2...2)
            case .dive:
                let d = pipTarget; if d.i % max(1, views.count) == i && d.ph > 0.47 && d.ph < 0.7 { dy = -3 }
            case .wreck:
                let d = abs(cx - ballX); if d < 28 { dx = cos(q * 2.2 - .pi / 2) * 9 * (1 - d / 28); dy = 2 }
            case .flash:
                let f = q.truncatingRemainder(dividingBy: 1.2); a = f < 0.5 ? 0.15 + f * 1.7 : 1
            case .tongue:
                let tg = tongue
                if 1 + tg.i % max(1, views.count - 1) == i && tg.ph > 0.4 {
                    let pull = min(1, (tg.ph - 0.4) / 0.4)
                    dx = -pull * (cx - 10); a = 1 - pull * 0.9
                }
            }
            dx += shake > 0 ? .random(in: -shake...shake) : 0
            dy += shake > 0 ? .random(in: -shake...shake) / 2 : 0
            v.wantsLayer = true
            v.layer?.setAffineTransform(CGAffineTransform(translationX: dx, y: dy))
            v.alphaValue = a
            if !moved.contains(where: { $0 === v }) { moved.append(v) }
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard isRunning else { return }
        let w = bounds.width, h = bounds.height
        func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); r.fill() }
        switch kind {
        case .rockets:
            for r in 0..<4 {
                let p = rocket(r)
                if p.flying {
                    fill(NSRect(x: p.x, y: p.y, width: 16, height: 6), NSColor(white: 0.93, alpha: 1))
                    fill(NSRect(x: p.x + 16, y: p.y + 1, width: 4, height: 4), Self.red)
                    fill(NSRect(x: p.x + 3, y: p.y - 1, width: 4, height: 2), Self.red)
                    fill(NSRect(x: p.x - 9 - .random(in: 0...3), y: p.y + 1, width: 9, height: 4), Self.yellow)
                    fill(NSRect(x: p.x - 15, y: p.y + 2, width: 6, height: 2), Self.orange)
                } else if p.age > 0 && p.age < 0.6 {
                    let k = p.age / 0.6, rad = 4 + k * 26
                    Self.yellow.withAlphaComponent(1 - k).setFill()
                    NSBezierPath(ovalIn: NSRect(x: w - 14 - rad, y: p.y + 3 - rad, width: rad * 2, height: rad * 2)).fill()
                    NSColor.white.withAlphaComponent(1 - k).setFill()
                    NSBezierPath(ovalIn: NSRect(x: w - 14 - rad / 2, y: p.y + 3 - rad / 2, width: rad, height: rad)).fill()
                }
            }
        case .tsunami:
            let alpha = q > 4.2 ? max(0, 1 - (q - 4.2) / 0.8) : 1
            let front = min(waveX, w + 30)
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 0, y: h))
            var x: CGFloat = 0
            while x <= front {
                let height = min(26, (front - x) * 0.4 + 6)
                path.line(to: NSPoint(x: x, y: h - height + sin(x * 0.25 + q * 9) * 1.5))
                x += 3
            }
            path.line(to: NSPoint(x: front, y: h)); path.close()
            NSColor(srgbRed: 0.18, green: 0.5, blue: 0.88, alpha: 0.85 * alpha).setFill(); path.fill()
            var f = max(0, front - 28)
            while f < front {
                let height = min(26, (front - f) * 0.4 + 6)
                fill(NSRect(x: f, y: h - height - 1.5, width: 3, height: 1.5), NSColor.white.withAlphaComponent(alpha))
                f += 4
            }
        case .glitch:
            if Bool.random() {
                for k in 0..<8 {
                    fill(NSRect(x: .random(in: 0...w), y: .random(in: 0...h), width: .random(in: 30...140), height: .random(in: 1...3)),
                         [NSColor(srgbRed: 1, green: 0, blue: 0.3, alpha: 0.9), Self.cyan, NSColor(srgbRed: 0.5, green: 1, blue: 0, alpha: 0.9)][k % 3])
                }
            }
            for k in 0..<3 {
                let path = NSBezierPath()
                var p = NSPoint(x: 0, y: .random(in: 5...25))
                path.move(to: p)
                while p.x < w { p = NSPoint(x: p.x + .random(in: 25...60), y: .random(in: 0...h)); path.line(to: p) }
                path.lineWidth = 1.5; (k % 2 == 0 ? Self.cyan : Self.yellow).setStroke(); path.stroke()
            }
        case .scratch:
            for m in marks {
                let p = NSBezierPath()
                for k in 0..<3 { p.move(to: NSPoint(x: m.x + CGFloat(k) * 4, y: 3)); p.line(to: NSPoint(x: m.x + CGFloat(k) * 4 - 12, y: 27)) }
                p.lineWidth = 1.5; NSColor.white.withAlphaComponent(m.a).setStroke(); p.stroke()
            }
            let back = q >= 2.2
            Cast.paint(Cast.mochi, x: catX, top: 8 + abs(sin(q * 25)) * -1.5, px: 1.6, flip: back)
            for k in 0..<3 { fill(NSRect(x: back ? catX + 24 + CGFloat(k) * 6 : catX - 8 - CGFloat(k) * 6, y: 10 + CGFloat(k) * 4, width: 5, height: 1), NSColor(white: 1, alpha: 0.5)) }
        case .scream:
            for k in 0..<5 {
                let r = (q * 110 + CGFloat(k) * 50).truncatingRemainder(dividingBy: w)
                let arc = NSBezierPath()
                arc.appendArc(withCenter: NSPoint(x: -10, y: h / 2), radius: r, startAngle: -35, endAngle: 35)
                arc.lineWidth = 2.5; Self.yellow.withAlphaComponent(max(0, 1 - r / w)).setStroke(); arc.stroke()
            }
            NSAttributedString(string: "AAAAA!", attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .heavy), .foregroundColor: NSColor.white])
                .draw(at: NSPoint(x: 6 + sin(q * 40) * 1.5, y: 5))
        case .dive:
            let views = targets(), d = pipTarget
            if let v = views[safe: d.i % max(1, views.count)] {
                let tx = convert(v.bounds, from: v).midX, from = d.i == 0 ? -20 : (views[safe: (d.i - 1) % views.count].map { convert($0.bounds, from: $0).midX } ?? 0)
                let px = from + (tx - from) * d.ph, py = 2 - sin(d.ph * .pi) * 10 + (d.ph > 0.45 ? 8 : 0)
                Cast.paint(Cast.pip, x: px - 10, top: max(-4, py), px: 1.6)
            }
        case .wreck:
            fill(NSRect(x: 0, y: 0, width: w, height: 2), Self.yellow)
            let line = NSBezierPath(); line.move(to: NSPoint(x: w / 2, y: 1)); line.line(to: NSPoint(x: ballX, y: 21))
            line.lineWidth = 1.5; NSColor(white: 0.6, alpha: 1).setStroke(); line.stroke()
            NSColor(white: 0.22, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: ballX - 8, y: 14, width: 16, height: 16)).fill()
        case .flash:
            let f = q.truncatingRemainder(dividingBy: 1.2)
            if f < 0.25 { fill(bounds, NSColor.white.withAlphaComponent(1 - f / 0.25)) }
            for k in 0..<7 {
                let a = q * 3 + CGFloat(k)
                NSAttributedString(string: "✦", attributes: [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: Self.yellow])
                    .draw(at: NSPoint(x: 30 + CGFloat(k) * 60 + sin(a) * 6, y: 8 + cos(a) * 6))
            }
        case .tongue:
            let views = targets(), tg = tongue
            if views.count > 1, let v = views[safe: 1 + tg.i % (views.count - 1)] {
                let tx = convert(v.bounds, from: v).midX
                let reach = tg.ph < 0.4 ? tg.ph / 0.4 : max(0, 1 - (tg.ph - 0.4) / 0.4)
                let tip = (tx - 2) * reach
                let path = NSBezierPath(); path.move(to: NSPoint(x: 0, y: 15)); path.line(to: NSPoint(x: tip, y: 15))
                path.lineWidth = 4; NSColor(srgbRed: 1, green: 0.44, blue: 0.57, alpha: 1).setStroke(); path.stroke()
                NSColor(srgbRed: 1, green: 0.24, blue: 0.43, alpha: 1).setFill()
                NSBezierPath(ovalIn: NSRect(x: tip - 3, y: 12, width: 6, height: 6)).fill()
            }
        case .feathers: break
        }
        for p in parts {
            p.color.withAlphaComponent(min(1, p.life)).setFill()
            NSRect(x: p.x, y: p.y, width: p.feather ? 4 : 1.8, height: p.feather ? 1.6 : 1.8).fill()
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
