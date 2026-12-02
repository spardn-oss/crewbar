import AppKit

/// A mini "work map" for the Touch Bar: every tool call Claude makes is sorted
/// into one of ten stations, and the bar lights the station that's running.
/// Same idea and rules as the work-map mod this was modelled on.
enum Station: String, CaseIterable {
    case you = "You", model = "Model", memory = "Memory", files = "Files", shell = "Shell"
    case remote = "Remote", network = "Network", browser = "Browser", agents = "Agents", skills = "Skills"

    /// SF Symbol drawn in the strip.
    var symbol: String {
        switch self {
        case .you: return "person.fill"
        case .model: return "cpu"
        case .memory: return "brain"
        case .files: return "doc.text"
        case .shell: return "terminal"
        case .remote: return "desktopcomputer"
        case .network: return "globe"
        case .browser: return "macwindow"
        case .agents: return "person.3.fill"
        case .skills: return "bolt.fill"
        }
    }

    /// Which station a tool call belongs to, and a short label for it.
    static func classify(tool: String, input: HookEvent.ToolInput?) -> (station: Station, label: String) {
        let i = input ?? HookEvent.ToolInput()
        let path = i.filePath ?? i.path ?? ""
        switch tool {
        case "Bash":
            let cmd = i.command ?? ""
            let label = String((i.description ?? cmd.split(separator: " ").first.map(String.init) ?? "shell").prefix(60))
            if cmd.range(of: #"\b(ssh|scp)\b"#, options: .regularExpression) != nil { return (.remote, label) }
            if cmd.range(of: #"\b(curl|gh|git push|git pull|git clone|npm install|pip install|rsync)\b"#,
                         options: .regularExpression) != nil { return (.network, label) }
            return (.shell, label)
        case "Read", "Edit", "Write", "Grep", "Glob", "NotebookEdit", "MultiEdit":
            let name = (path as NSString).lastPathComponent
            return (path.contains("/memory/") ? .memory : .files, name.isEmpty ? tool : "\(tool) \(name)")
        case "Agent", "Task", "Workflow", "SendMessage", "TaskStop":
            return (.agents, String((i.description ?? tool).prefix(60)))
        case "Skill", "ToolSearch":
            return (.skills, String((i.skill ?? i.query ?? tool).prefix(60)))
        default:
            let last = tool.components(separatedBy: "__").last ?? tool
            if tool.contains("Browser") || tool.contains("chrome") { return (.browser, last) }
            if tool.hasPrefix("mcp__") || tool == "WebFetch" || tool == "WebSearch" { return (.network, last) }
            return (.model, tool)
        }
    }
}

/// One step on the map.
struct WorkStep: Equatable {
    enum Status: Equatable { case running, done, failed }
    var id: String
    var station: Station
    var label: String
    var status: Status
    var at: Date
    var seconds: TimeInterval = 0
}

/// A session's steps (the last 50) and per-station counts.
struct WorkLog: Equatable {
    private(set) var steps: [WorkStep] = []
    private(set) var counts: [Station: Int] = [:]

    mutating func add(_ s: WorkStep) {
        steps.append(s)
        if steps.count > 50 { steps.removeFirst(steps.count - 50) }
        counts[s.station, default: 0] += 1
    }

    /// Marks a running step finished; with no id, the newest running one.
    mutating func finish(id: String?, failed: Bool, at now: Date) {
        guard let i = steps.lastIndex(where: { $0.status == .running && (id == nil || $0.id == id) }) else { return }
        steps[i].status = failed ? .failed : .done
        steps[i].seconds = now.timeIntervalSince(steps[i].at)
    }

    /// A turn ended: nothing is still running.
    mutating func settle(at now: Date) {
        for i in steps.indices where steps[i].status == .running {
            steps[i].status = .done
            steps[i].seconds = now.timeIntervalSince(steps[i].at)
        }
    }

    var running: WorkStep? { steps.last { $0.status == .running } }

    /// How each station looks now: running beats failed beats recently used.
    func state(of station: Station, now: Date = Date()) -> WorkStep.Status? {
        let recent = steps.suffix(8) + steps.filter { now.timeIntervalSince($0.at) < 90 }
        let mine = recent.filter { $0.station == station }
        if mine.contains(where: { $0.status == .running }) { return .running }
        if mine.contains(where: { $0.status == .failed }) { return .failed }
        return mine.isEmpty ? nil : .done
    }
}

// MARK: - Views

private let amber = NSColor(srgbRed: 0.94, green: 0.71, blue: 0.35, alpha: 1)
private let gold = NSColor(srgbRed: 0.85, green: 0.65, blue: 0.37, alpha: 1)
private let failRed = NSColor(srgbRed: 0.94, green: 0.27, blue: 0.27, alpha: 1)
private let idleGrey = NSColor(srgbRed: 0.35, green: 0.38, blue: 0.44, alpha: 1)

/// The ten stations in a row. Running glows amber, recent ones are gold with a
/// count, failed ones red. Tap it to see the last steps.
final class WorkStripView: NSView {
    var onTap: (() -> Void)?
    private var log = WorkLog()
    private var glowPhase: CGFloat = 0
    private var timer: Timer?
    private static let cell: CGFloat = 18

    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = [.direct]
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: CGFloat(Station.allCases.count) * Self.cell + 8),
            heightAnchor.constraint(equalToConstant: 30),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    func update(_ log: WorkLog) {
        self.log = log
        needsDisplay = true
    }

    // The amber glow breathes while something runs; the timer only lives on screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { return }
        let t = Timer(timeInterval: 1.0 / 10.0, repeats: true) { [weak self] _ in
            guard let self = self, self.log.running != nil, !self.isHiddenOrHasHiddenAncestor else { return }
            self.glowPhase += 0.5
            self.needsDisplay = true
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    deinit { timer?.invalidate() }

    override func touchesEnded(with event: NSEvent) { if !TouchGate.blocked(event) { onTap?() } }
    override func mouseUp(with event: NSEvent) { onTap?() }

    /// Tinted symbols are built once and reused: rebuilding them on every frame of
    /// the glow kept CrewBar busy at ~35% CPU.
    private static var icons: [String: NSImage] = [:]
    private static func icon(_ station: Station, _ color: NSColor) -> NSImage? {
        let key = station.rawValue + "|" + color.description
        if let hit = icons[key] { return hit }
        let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let img = NSImage(systemSymbolName: station.symbol, accessibilityDescription: station.rawValue)?
            .withSymbolConfiguration(config) else { return nil }
        // Render once into a bitmap so drawing is a plain blit.
        let out = NSImage(size: img.size, flipped: false) { r in img.draw(in: r); return true }
        out.cacheMode = .always
        icons[key] = out
        return out
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.07, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 7, yRadius: 7).fill()
        let now = Date()
        for (k, station) in Station.allCases.enumerated() {
            let x = 4 + CGFloat(k) * Self.cell
            let state = log.state(of: station, now: now)
            let color: NSColor = state == .running ? amber : state == .failed ? failRed : state == .done ? gold : idleGrey
            // Running glows brightest; every station used this turn (gold) glows softly too.
            if state == .running || state == .done {
                let breathe = (sin(glowPhase + CGFloat(k)) + 1) / 2
                (state == .running ? amber.withAlphaComponent(0.12 + 0.1 * breathe) : gold.withAlphaComponent(0.07 + 0.04 * breathe)).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 2, width: Self.cell - 1, height: 26), xRadius: 5, yRadius: 5).fill()
            }
            if let img = Self.icon(station, color) {
                let s = img.size
                img.draw(in: NSRect(x: x + (Self.cell - 1 - s.width) / 2, y: 6, width: s.width, height: s.height))
            }
            if let n = log.counts[station], n > 0 {
                let t = NSAttributedString(string: "\(n)", attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 7, weight: .regular),
                    .foregroundColor: state == nil ? idleGrey : color.withAlphaComponent(0.8)])
                t.draw(at: NSPoint(x: x + (Self.cell - 1 - t.size().width) / 2, y: 19))
            }
        }
    }
}

/// Two lines: the session's name (white) and what it's doing under it
/// ("● Shell · make test · 3.2s · 11 steps", amber while a step runs).
final class NowView: NSView {
    private var top = ""
    private var bottom = ""
    private var busy = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.init(1), for: .horizontal)
        setContentCompressionResistancePriority(.init(1), for: .horizontal)
        heightAnchor.constraint(equalToConstant: 30).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 30) }

    func update(top: String, bottom: String, busy: Bool) {
        guard top != self.top || bottom != self.bottom || busy != self.busy else { return }
        self.top = top; self.bottom = bottom; self.busy = busy
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: top, attributes: [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.white, .paragraphStyle: para,
        ]).draw(in: NSRect(x: 0, y: 2, width: bounds.width, height: 14))
        NSAttributedString(string: bottom, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular),
            .foregroundColor: busy ? amber : NSColor(srgbRed: 0.55, green: 0.58, blue: 0.63, alpha: 1), .paragraphStyle: para,
        ]).draw(in: NSRect(x: 0, y: 16, width: bounds.width, height: 13))
    }
}
