import AppKit

/// Claude working while you're in another app: Clawd climbs up at the end of that
/// app's bar, sparks circling, with the session name and what it's doing. Tap → Claude's bar.
final class PeekView: NSView {
    var onTap: (() -> Void)?
    private var name = "Claude"
    private var activity = "Working"
    private var shownAt = CACurrentMediaTime()
    private var timer: Timer?
    static let width: CGFloat = 170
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

    func update(name: String, mood: ClawdView.Mood, hard: Bool) {
        self.name = TouchBarController.short(name, 18)
        activity = Self.activity(mood)
        needsDisplay = true
        clawd.mood = mood
        clawd.workingHard = hard
    }

    static func activity(_ m: ClawdView.Mood) -> String {
        switch m {
        case .thinking: return "Thinking"
        case .researching: return "Researching"
        case .editing: return "Editing files"
        case .running: return "Running a command"
        case .skills: return "Using a skill"
        case .agents: return "Agents working"
        case .compacting: return "Compacting"
        default: return "Working"
        }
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
        let right = bounds.width - Self.clawdWidth - 3
        let n = NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold), .foregroundColor: NSColor.white])
        let a = NSAttributedString(string: activity, attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor(srgbRed: 0.95, green: 0.69, blue: 0.35, alpha: 1)])
        n.draw(at: NSPoint(x: max(0, right - n.size().width), y: 1))
        a.draw(at: NSPoint(x: max(0, right - a.size().width), y: 15))
    }
}
