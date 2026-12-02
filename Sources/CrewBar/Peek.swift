import AppKit

/// Claude working while you're in another app: a small chip at the end of that app's bar,
/// Clawd acting out the work (beam, punches, magnifier…) with an orange dot. Tap → Claude's bar.
final class PeekView: NSView {
    var onTap: (() -> Void)?
    private var shownAt = CACurrentMediaTime()
    private var timer: Timer?
    static let width: CGFloat = 84   // compact: Clawd plus a slim column for the dot and the usage
    static let clawdWidth: CGFloat = 66
    /// The real Clawd, so the peek acts out every mood (beam, punches, magnifier, wand, mini Clawds).
    private let clawd = ClawdView(frame: NSRect(x: 0, y: 0, width: PeekView.clawdWidth, height: 30))

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.width, height: 30) }
    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = [.direct]
        clipsToBounds = true
        clawd.slappable = false
        clawd.mirrored = true      // faces the bar, so the work points in, not off the edge
        clawd.onTap = { [weak self] in self?.onTap?() }
        addSubview(clawd)
        place()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { timer?.invalidate() }

    override var isHidden: Bool {
        didSet { if oldValue && !isHidden { shownAt = CACurrentMediaTime() } }   // climb up again each time
    }

    /// The 5-hour usage under the working Clawd ("62%"), coloured like the meters.
    private var usage: Double?
    func update(name: String, mood: ClawdView.Mood, hard: Bool, usage: Double? = nil) {
        if usage != self.usage { self.usage = usage; needsDisplay = true }
        clawd.mood = mood
        clawd.workingHard = hard
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { return }
        shownAt = CACurrentMediaTime()
        place()
        guard !ClawdView.minimal else { return }   // minimal: no climbing
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self = self, !self.isHiddenOrHasHiddenAncestor else { return }
            self.place()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func touchesEnded(with event: NSEvent) { if !TouchGate.blocked(event) { onTap?() } }
    override func mouseUp(with event: NSEvent) { onTap?() }

    /// Clawd climbs up from below the bar in 0.6 s.
    private func place() {
        let t = CGFloat(CACurrentMediaTime() - shownAt)
        let rise = ClawdView.minimal ? 0 : max(0, 1 - t / 0.6)
        clawd.frame = NSRect(x: bounds.width - Self.clawdWidth, y: (rise * 22).rounded(), width: Self.clawdWidth, height: 30)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Claude is working: a small orange dot in the corner.
        NSColor(srgbRed: 0.95, green: 0.65, blue: 0.36, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 1, y: 2, width: 5, height: 5)).fill()
        if let u = usage {
            let a = NSAttributedString(string: "\(Int(u.rounded()))%", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .bold), .foregroundColor: PlanLimits.color(u)])
            a.draw(at: NSPoint(x: 1, y: bounds.height - a.size().height))
        }
    }
}
