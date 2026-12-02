import AppKit

/// The video bar's seek dial.
///  - Wheel: drag to move the video to any point, the real time showing ("12:40 / 42:10");
///    a fast drag or a flick covers more ground.
///  - Hold half a second: the speed bar (0.5× … 2×); tap one and the video really plays at it.
///    Hold again, or wait 4 s, for the wheel.
/// It talks to the video through VideoBridge (browsers, QuickTime). When that isn't
/// available (the browser setting is off, or another player) it falls back to the player's
/// own back / forward keys, 5–10 s a step, and YouTube's speed keys.
/// Touch rules (timers during touches, mouse path, TouchGate): see docs/TOUCH.md.
final class SeekDial: NSView {
    static let width: CGFloat = 150   // its smallest; it stretches into whatever room the row has
    static let rates: [Double] = [0.5, 1, 1.25, 1.5, 2]

    private let back: String, fwd: String, secs: Int
    private var app: String { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }

    // The video, as last read (and where it is now, counting on from then).
    private var video: VideoBridge.State?, videoAt: CFTimeInterval = 0
    private var bridgeOK: Bool?                 // nil = not tried yet
    private var target: Double?                 // where a scrub is taking it
    private var sentAt: CFTimeInterval = 0
    private var poll: Timer?
    /// The video's state as read (paused, full screen): the bar's play and full-screen buttons follow it.
    var onState: ((VideoBridge.State) -> Void)?
    /// The front browser tab's title, for when the player tells macOS only its own name ("Netflix").
    var pageTitle: () -> String? = { nil }

    /// The best name for what's playing: the player's own title, unless that's just the site's
    /// name; then the tab title without the browser and site names.
    static func showName(nowPlaying: String?, page: String?) -> String? {
        let sites = ["Netflix", "YouTube", "Prime Video", "Disney+ Hotstar", "Hotstar", "JioCinema", "SonyLIV", "ZEE5", "Disney+"]
        if let n = nowPlaying, !n.isEmpty, !sites.contains(n) { return n }
        var p = page ?? ""
        for mark in [" - Google Chrome", " - Brave", " - Microsoft Edge", " — Mozilla Firefox", " - Mozilla Firefox", " - Opera", " - Audio playing", " – Audio playing"] {
            if let r = p.range(of: mark, options: .backwards) { p = String(p[..<r.lowerBound]) }
        }
        for site in sites { for sep in [" | ", " - ", " – ", " · "] where p.hasSuffix(sep + site) { p = String(p.dropLast(sep.count + site.count)) } }
        p = p.trimmingCharacters(in: .whitespaces)
        if p.hasPrefix("("), let close = p.firstIndex(of: ")") { p = String(p[p.index(after: close)...]).trimmingCharacters(in: .whitespaces) }   // "(3) Title"
        return p.isEmpty || sites.contains(p) ? nil : p   // only a site's name: nothing worth showing
    }
    /// Read again shortly (after play/pause or full screen was pressed).
    func refreshSoon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() } }
    private var videoApp = ""                   // the app the last read came from
    /// The bridge is usable for the app in front now (not a stale read from another app).
    private var live: Bool { bridgeOK == true && videoApp == app }

    private var speedMode = false
    private var off: CGFloat = 0, acc: CGFloat = 0, total = 0
    private var lastX: CGFloat?, lastT: CFTimeInterval = 0, startX: CGFloat = 0
    private var vel: CGFloat = 0, moved = false, swallow = false
    private var holdTimer: Timer?, spin: Timer?, speedTimer: Timer?
    private var labelUntil: CFTimeInterval = 0, flashText: String?, flashUntil: CFTimeInterval = 0
    static let rib: CGFloat = 9

    init(back: String, fwd: String, secs: Int) {
        self.back = back; self.fwd = fwd; self.secs = secs
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 30))
        allowedTouchTypes = [.direct]
        wantsLayer = true
        setContentHuggingPriority(.init(1), for: .horizontal)   // takes any free room in the row
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { [holdTimer, spin, speedTimer, poll].forEach { $0?.invalidate() } }
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.width, height: 30) }

    // While on screen: read the video every 3 s (it counts on in between); off screen, nothing.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        poll?.invalidate(); poll = nil
        guard window != nil else { return }
        refresh()
        var tick = 0
        poll = Timer.duringTouches(1, repeats: true) { [weak self] _ in
            tick += 1
            if tick % 3 == 0 { self?.refresh() } else { self?.needsDisplay = true }   // the clock moves every second
        }
    }

    private func refresh() {
        let a = app
        guard VideoBridge.supports(a) else { bridgeOK = false; video = nil; return }
        guard target == nil else { return }
        VideoBridge.read(a) { [weak self] s in
            guard let self = self, self.target == nil else { return }
            if let s = s { self.video = s; self.videoAt = CACurrentMediaTime(); self.bridgeOK = true; self.videoApp = a; self.onState?(s) }
            else { self.bridgeOK = false; self.video = nil }
            self.needsDisplay = true
        }
    }

    private var now: Double? {
        if let t = target { return t }
        guard let v = video, videoApp == app else { return nil }
        return v.paused ? v.time : min(v.duration, v.time + (CACurrentMediaTime() - videoAt) * v.rate)
    }

    // MARK: Touch (touches and mouse events, the same code)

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
    override func touchesEnded(with event: NSEvent) {
        // Part of a 2- or 3-finger swipe: tidy up, but never pick a speed.
        end(TouchGate.blocked(event) ? nil : event.touches(matching: .ended, in: self).first?.location(in: self).x)
    }
    override func touchesCancelled(with event: NSEvent) { end(nil) }
    override func mouseDown(with event: NSEvent) { begin(convert(event.locationInWindow, from: nil).x) }
    override func mouseDragged(with event: NSEvent) { move(convert(event.locationInWindow, from: nil).x) }
    override func mouseUp(with event: NSEvent) { end(convert(event.locationInWindow, from: nil).x) }

    private func begin(_ x: CGFloat) {
        if spin != nil { spin?.invalidate(); spin = nil; finishScrub() }   // a new touch stops a flick where it is
        lastX = x; startX = x; lastT = CACurrentMediaTime(); vel = 0; total = 0; moved = false
        holdTimer?.invalidate()
        holdTimer = Timer.duringTouches(0.5, repeats: false) { [weak self] _ in
            guard let self = self, !self.moved, !TouchGate.recent else { return }
            self.swallow = true                       // this touch opened / closed the speed bar
            self.speedMode ? self.closeSpeed() : self.openSpeed()
        }
    }

    private func move(_ x: CGFloat) {
        guard let lx = lastX, !speedMode else { return }
        if abs(x - startX) > 6 { moved = true; holdTimer?.invalidate() }
        let t = CACurrentMediaTime(), dx = x - lx
        vel = dx / CGFloat(max(0.008, t - lastT)) / 60          // points per frame at 60 fps
        lastX = x; lastT = t
        turn(dx)
    }

    private func end(_ x: CGFloat?) {
        holdTimer?.invalidate(); holdTimer = nil
        if CACurrentMediaTime() - lastT > 0.1 { vel = 0 }   // the finger rested before lifting: no flick
        lastX = nil
        if swallow { swallow = false; return }
        if speedMode {                                   // a tap on a speed
            if let x = x, !moved { pickRate(at: x) }
            return
        }
        if moved && abs(vel) > 1.5 {                     // a flick: keep going, slowing down
            spin = Timer.duringTouches(1.0 / 60, repeats: true) { [weak self] t in
                guard let self = self else { t.invalidate(); return }
                self.turn(self.vel); self.vel *= 0.92
                if abs(self.vel) < 0.6 { t.invalidate(); self.spin = nil; self.finishScrub() }
            }
        } else { finishScrub() }
    }

    // MARK: Scrub

    /// The wheel turned by dx points: move the video (or press the player's keys).
    private func turn(_ dx: CGFloat) {
        off += dx
        // Like pulling a timeline under your finger: right to left goes forward, left to right back.
        let dx = -dx
        if live, let v = video, let cur = now {
            // 1 s per 2 pt; a fast drag or flick covers 6× the ground.
            let fast: Double = abs(vel) > 6 ? 6 : 1
            target = max(0, min(v.duration - 1, cur + Double(dx) / 2 * fast))
            labelUntil = CACurrentMediaTime() + 1.2
            if CACurrentMediaTime() - sentAt > 0.15 { send() }
        } else {
            acc += dx
            while abs(acc) >= Self.rib {
                let s: CGFloat = acc > 0 ? 1 : -1
                acc -= s * Self.rib
                KeySender.press(s > 0 ? fwd : back)
                total += s > 0 ? secs : -secs
                labelUntil = CACurrentMediaTime() + 1.0
            }
        }
        needsDisplay = true
    }

    private func send() {
        guard let t = target else { return }
        sentAt = CACurrentMediaTime()
        VideoBridge.seek(app, to: t)
    }

    private func finishScrub() {
        guard let t = target else { needsDisplay = true; return }
        VideoBridge.seek(app, to: t) { [weak self] _ in
            guard let self = self else { return }
            // Count on from where it landed; read the truth again shortly.
            if var v = self.video { v.time = t; self.video = v; self.videoAt = CACurrentMediaTime() }
            self.target = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
        }
        needsDisplay = true
    }

    // MARK: Speed

    private func openSpeed() { speedMode = true; keepSpeedOpen() }
    private func closeSpeed() { speedMode = false; speedTimer?.invalidate(); needsDisplay = true }
    private func keepSpeedOpen() {
        speedTimer?.invalidate()
        speedTimer = Timer.duringTouches(4, repeats: false) { [weak self] _ in self?.closeSpeed() }
        needsDisplay = true
    }

    private func pickRate(at x: CGFloat) {
        let i = max(0, min(Self.rates.count - 1, Int((x - 4) / (bounds.width - 8) * CGFloat(Self.rates.count))))
        let r = Self.rates[i]
        keepSpeedOpen()
        guard live else { speedByKeys(r); return }
        VideoBridge.setRate(app, r) { [weak self] ok in
            guard let self = self else { return }
            if ok, var v = self.video { v.rate = r; self.video = v; self.videoAt = CACurrentMediaTime(); self.keyRate = r }
            else { self.speedByKeys(r) }   // Chrome refuses speed from the system: YouTube's own keys
            self.needsDisplay = true
        }
    }

    /// Speed without the bridge: YouTube's own keys (0.25 a step), counted from the last pick.
    private func speedByKeys(_ r: Double) {
        if back == "j" {
            let steps = Int(((r - keyRate) / 0.25).rounded())
            for _ in 0..<abs(steps) { KeySender.press(steps > 0 ? "shift+." : "shift+,") }
            keyRate = r
        } else {
            flash(VideoBridge.jsOff ? "Speed: View › Developer › Allow JS from Apple Events" : "No speed control here")
        }
        needsDisplay = true
    }
    private var keyRate: Double = 1

    private func flash(_ s: String) {
        flashText = s; flashUntil = CACurrentMediaTime() + 2; needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.05) { [weak self] in self?.needsDisplay = true }
    }

    // MARK: Drawing

    static let accent = NSColor(srgbRed: 1, green: 0.48, blue: 0.27, alpha: 1)

    static func clock(_ s: Double) -> String {
        let n = max(0, Int(s.rounded())), h = n / 3600, m = n / 60 % 60, sec = n % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0, dy: 1)
        NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1).setFill()
        NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
        let t = CACurrentMediaTime()
        if speedMode {
            let cur = keyRate
            let w = (bounds.width - 8) / CGFloat(Self.rates.count)
            for (i, rate) in Self.rates.enumerated() {
                let cell = NSRect(x: 4 + CGFloat(i) * w + 1, y: 4, width: w - 2, height: 22)
                (abs(rate - cur) < 0.01 ? Self.accent : NSColor(white: 0.18, alpha: 1)).setFill()
                NSBezierPath(roundedRect: cell, xRadius: 5, yRadius: 5).fill()
                label(String(format: "%g×", rate), x: cell.midX, y: 8, size: 10, color: .white, center: true)
            }
            if let f = flashText, t < flashUntil { pill(f, strong: true) }
            return
        }
        // With a video read: its title and time on the left, the wheel on the right. Without: wheel only.
        let info = live && (video?.duration ?? 0) > 0 && now != nil
        let left: CGFloat = info ? (bounds.width * 0.38).rounded() : 0
        if info, let v = video, let cur = now {
            let speed = abs(v.rate - 1) > 0.01 ? String(format: " · %g×", v.rate) : ""
            // The show's name, or (when the player gives only the site's name) the time left.
            text(Self.showName(nowPlaying: v.title, page: pageTitle()) ?? Self.clock(v.duration - cur) + " left", x: 7, y: 3, width: left - 10, size: 10, color: .white, weight: .semibold)
            text(Self.clock(cur) + " / " + Self.clock(v.duration) + speed, x: 7, y: 16, width: left - 10, size: 9,
                 color: target != nil ? Self.accent : NSColor(white: 0.62, alpha: 1), weight: .medium, mono: true)
            NSColor(white: 0.2, alpha: 1).setFill()
            NSRect(x: left - 1, y: 6, width: 1, height: bounds.height - 12).fill()
        }
        // Ribs on a turning drum: full height at the notch, shrinking and fading to the edges.
        let mid = left + (bounds.width - left) / 2, span = (bounds.width - left) / 2
        var x = left + ((off.truncatingRemainder(dividingBy: Self.rib) + Self.rib).truncatingRemainder(dividingBy: Self.rib))
        while x < bounds.width {
            let c = min(1, abs(x - mid) / span)
            let h = 18 * (1 - c * 0.45), w = 2.2 * (1 - c * 0.5)
            NSColor(white: 0.82, alpha: 1 - c * 0.85).setFill()
            NSBezierPath(roundedRect: NSRect(x: x - w / 2, y: 16 - h / 2, width: w, height: h), xRadius: w / 2, yRadius: w / 2).fill()
            x += Self.rib
        }
        Self.accent.setFill()
        NSBezierPath(roundedRect: NSRect(x: mid - 1.5, y: 5, width: 3, height: 22), xRadius: 1.5, yRadius: 1.5).fill()
        // How far into the video, along the bottom.
        if info, let v = video, let cur = now {
            Self.accent.setFill()
            NSRect(x: 2, y: bounds.height - 3, width: (bounds.width - 4) * CGFloat(min(1, cur / v.duration)), height: 2).fill()
        }
        if let f = flashText, t < flashUntil { pill(f, strong: true) }
        else if video == nil, total != 0, t < labelUntil {
            pill((total > 0 ? "+" : "−") + "\(abs(total)) s", strong: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { [weak self] in self?.needsDisplay = true }
        }
    }

    /// One line of text, cut with "…" to fit `width`.
    private func text(_ s: String, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat, color: NSColor, weight: NSFont.Weight, mono: Bool = false) {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
        let font = mono ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
            .draw(with: NSRect(x: x, y: y, width: max(0, width), height: size + 4), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func pill(_ s: String, strong: Bool) {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold), .foregroundColor: NSColor.white])
        let rect = NSRect(x: 4, y: 3, width: a.size().width + 8, height: 11)
        (strong ? Self.accent : NSColor(white: 0.07, alpha: 0.85)).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        a.draw(at: NSPoint(x: rect.minX + 4, y: rect.minY))
    }

    private func label(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat, color: NSColor, center: Bool) {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: color])
        a.draw(at: NSPoint(x: center ? x - a.size().width / 2 : x, y: y))
    }
}
