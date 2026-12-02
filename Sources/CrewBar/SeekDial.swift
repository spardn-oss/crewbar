import AppKit

/// The video bar's seek dial, two modes in one control (hold it half a second to switch):
///  - wheel: drag the ribs; every rib is one press of the player's own back / forward key,
///    and a flick keeps spinning, slowing down;
///  - speed: hold and push; a little = 2 presses a second, further = 4, the edge = 8. Let go to stop.
/// It only presses keys the player already has (YouTube j / l, the arrows elsewhere), so it
/// works on every site and app the video pack covers.
final class SeekDial: NSView {
    static let width: CGFloat = 150   // its smallest; it stretches into whatever room the row has
    /// The mode stays the same from one video to the next.
    private static var speedMode = false

    private let back: String, fwd: String, secs: Int
    private var off: CGFloat = 0          // the wheel's turn, in points
    private var acc: CGFloat = 0          // movement not yet turned into a key press
    private var total = 0                 // seconds sought this gesture (for the label)
    private var lastX: CGFloat?, lastT: CFTimeInterval = 0, startX: CGFloat = 0
    private var vel: CGFloat = 0, push: CGFloat = 0
    private var holdTimer: Timer?, spin: Timer?, repeatT: Timer?
    private var labelUntil: CFTimeInterval = 0
    private var moved = false
    static let rib: CGFloat = 9

    init(back: String, fwd: String, secs: Int) {
        self.back = back; self.fwd = fwd; self.secs = secs
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 30))
        allowedTouchTypes = [.direct]
        wantsLayer = true
        setContentHuggingPriority(.init(1), for: .horizontal)   // takes any free room in the row
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { [holdTimer, spin, repeatT].forEach { $0?.invalidate() } }
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.width, height: 30) }

    // MARK: Touch

    override func touchesBegan(with event: NSEvent) {
        TouchGate.saw(event)
        guard let x = event.touches(matching: .began, in: self).first?.location(in: self).x else { return }
        begin(x)
    }
    override func touchesMoved(with event: NSEvent) {
        TouchGate.saw(event)
        guard !TouchGate.recent, let x = event.touches(matching: .moved, in: self).first?.location(in: self).x else { return }
        move(x)
    }
    override func touchesEnded(with event: NSEvent) { end() }
    override func touchesCancelled(with event: NSEvent) { end() }
    override func mouseDown(with event: NSEvent) { begin(convert(event.locationInWindow, from: nil).x) }
    override func mouseDragged(with event: NSEvent) { move(convert(event.locationInWindow, from: nil).x) }
    override func mouseUp(with event: NSEvent) { end() }

    private func begin(_ x: CGFloat) {
        spin?.invalidate(); spin = nil
        lastX = x; startX = x; lastT = CACurrentMediaTime(); vel = 0; push = 0; total = 0; moved = false
        // Hold still half a second: switch mode.
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self = self, !self.moved else { return }
            Self.speedMode.toggle()
            self.flash(Self.speedMode ? "Push to speed" : "Scroll wheel")
        }
        if Self.speedMode { startRepeating() }
        needsDisplay = true
    }

    private func move(_ x: CGFloat) {
        guard let lx = lastX else { return }
        if abs(x - startX) > 6 { moved = true; holdTimer?.invalidate() }
        let now = CACurrentMediaTime(), dx = x - lx
        lastX = x
        if Self.speedMode {
            push = max(-bounds.width / 2 + 10, min(bounds.width / 2 - 10, x - startX))
        } else {
            vel = dx / CGFloat(max(0.008, now - lastT)) / 60   // points per frame at 60 fps
            turn(dx)
        }
        lastT = now
        needsDisplay = true
    }

    private func end() {
        holdTimer?.invalidate(); holdTimer = nil
        lastX = nil; push = 0
        repeatT?.invalidate(); repeatT = nil
        if !Self.speedMode && moved && abs(vel) > 1.5 {           // a flick: keep spinning, slowing down
            spin = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
                guard let self = self else { t.invalidate(); return }
                self.turn(self.vel); self.vel *= 0.93
                if abs(self.vel) < 0.6 { t.invalidate(); self.spin = nil }
                self.needsDisplay = true
            }
        }
        needsDisplay = true
    }

    /// Wheel: every rib that passes the notch is one key press.
    private func turn(_ dx: CGFloat) {
        off += dx; acc += dx
        while abs(acc) >= Self.rib {
            let s: CGFloat = acc > 0 ? 1 : -1
            acc -= s * Self.rib
            step(s > 0)
        }
    }

    private func step(_ forward: Bool) {
        KeySender.press(forward ? fwd : back)
        total += forward ? secs : -secs
        labelUntil = CACurrentMediaTime() + 1.0
    }

    /// Speed: presses repeat while held, faster the further you push.
    private func startRepeating() {
        repeatT?.invalidate()
        var next = CACurrentMediaTime()
        repeatT = Timer.scheduledTimer(withTimeInterval: 1.0 / 32, repeats: true) { [weak self] _ in
            guard let self = self, abs(self.push) > 10 else { return }
            let now = CACurrentMediaTime()
            guard now >= next else { return }
            let edge = self.bounds.width / 2 - 10
            let rate: Double = abs(self.push) > edge * 0.75 ? 8 : abs(self.push) > edge * 0.4 ? 4 : 2
            next = now + 1 / rate
            self.step(self.push > 0)
            self.needsDisplay = true
        }
    }

    private var flashText: String?, flashUntil: CFTimeInterval = 0
    private func flash(_ s: String) { flashText = s; flashUntil = CACurrentMediaTime() + 1.2; needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in self?.needsDisplay = true } }

    // MARK: Drawing

    static let accent = NSColor(srgbRed: 1, green: 0.48, blue: 0.27, alpha: 1)

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0, dy: 1)
        NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1).setFill()
        NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
        let now = CACurrentMediaTime()
        let mid = bounds.midX
        if Self.speedMode {
            NSColor(white: 0.24, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 10, y: 14.5, width: bounds.width - 20, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()
            for (f, t) in [(0.08, "8×"), (0.26, "4×"), (0.74, "4×"), (0.92, "8×")] as [(CGFloat, String)] {
                label(t, x: bounds.width * f, y: 2, size: 7, color: NSColor(white: 0.5, alpha: 1), center: true)
            }
            let kx = mid + push
            Self.accent.withAlphaComponent(0.35).setFill()
            NSBezierPath(ovalIn: NSRect(x: kx - 11, y: 4, width: 22, height: 22)).fill()
            Self.accent.setFill()
            NSBezierPath(ovalIn: NSRect(x: kx - 8, y: 7, width: 16, height: 16)).fill()
        } else {
            // Ribs on a turning drum: full height at the notch, shrinking and fading to the edges.
            let span = bounds.width / 2
            var x = (off.truncatingRemainder(dividingBy: Self.rib) + Self.rib).truncatingRemainder(dividingBy: Self.rib)
            while x < bounds.width {
                let c = min(1, abs(x - mid) / span)
                let h = 20 * (1 - c * 0.45), w = 2.2 * (1 - c * 0.5)
                NSColor(white: 0.82, alpha: 1 - c * 0.85).setFill()
                NSBezierPath(roundedRect: NSRect(x: x - w / 2, y: 15 - h / 2, width: w, height: h), xRadius: w / 2, yRadius: w / 2).fill()
                x += Self.rib
            }
            Self.accent.setFill()
            NSBezierPath(roundedRect: NSRect(x: mid - 1.5, y: 3, width: 3, height: 24), xRadius: 1.5, yRadius: 1.5).fill()
        }
        // Mode bars at the right edge.
        for (i, on) in [!Self.speedMode, Self.speedMode].enumerated() {
            (on ? Self.accent : NSColor(white: 0.3, alpha: 1)).setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.width - 5, y: 8 + CGFloat(i) * 8, width: 2.5, height: 6), xRadius: 1.25, yRadius: 1.25).fill()
        }
        // What it did: "+30 s", or the mode name right after a switch.
        if let f = flashText, now < flashUntil {
            pill(f)
        } else if total != 0 && now < labelUntil {
            pill((total > 0 ? "+" : "−") + "\(abs(total)) s")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { [weak self] in self?.needsDisplay = true }
        }
    }

    private func pill(_ s: String) {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 9, weight: .semibold), .foregroundColor: NSColor.white])
        let w = a.size().width + 10
        let rect = NSRect(x: 4, y: 4, width: w, height: 12)
        Self.accent.setFill(); NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        a.draw(at: NSPoint(x: rect.minX + 5, y: rect.minY))
    }

    private func label(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat, color: NSColor, center: Bool) {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color])
        a.draw(at: NSPoint(x: center ? x - a.size().width / 2 : x, y: y))
    }
}
