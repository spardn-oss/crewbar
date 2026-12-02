import AppKit

/// The plan's usage limits (Pro / Max): the 5-hour and weekly windows Claude
/// Code reports to its status line as `rate_limits` — the same numbers as
/// "Plan usage limits" in the app. Documented at
/// https://code.claude.com/docs/en/statusline (fields `rate_limits.five_hour`
/// and `rate_limits.seven_day`, each `used_percentage` + `resets_at`).
struct PlanLimits: Equatable {
    struct Window: Equatable {
        var used: Double          // 0…100
        var resetsAt: Date
    }
    var fiveHour: Window?
    var weekly: Window?
    /// When Claude Code last reported these (they only arrive from a terminal session).
    var updatedAt: Date? = nil

    var isEmpty: Bool { fiveHour == nil && weekly == nil }

    /// Over an hour old: the meters fade, since usage may have moved since.
    func isStale(at now: Date = Date()) -> Bool {
        updatedAt.map { now.timeIntervalSince($0) > 3600 } ?? false
    }

    /// "just now", "updated 12m ago", "updated 2h ago", "updated 3d ago".
    static func ageText(_ d: Date, now: Date = Date()) -> String {
        let m = Int(now.timeIntervalSince(d) / 60)
        if m < 1 { return "updated just now" }
        if m < 60 { return "updated \(m)m ago" }
        if m < 48 * 60 { return "updated \(m / 60)h ago" }
        return "updated \(m / 1440)d ago"
    }

    /// Reads `rate_limits` from a status-line JSON payload; nil if it has none.
    static func parse(_ json: [String: Any]) -> PlanLimits? {
        guard let r = json["rate_limits"] as? [String: Any] else { return nil }
        func window(_ key: String) -> Window? {
            guard let w = r[key] as? [String: Any],
                  let used = (w["used_percentage"] as? NSNumber)?.doubleValue,
                  let reset = (w["resets_at"] as? NSNumber)?.doubleValue else { return nil }
            return Window(used: used, resetsAt: Date(timeIntervalSince1970: reset))
        }
        let limits = PlanLimits(fiveHour: window("five_hour"), weekly: window("seven_day"))
        return limits.isEmpty ? nil : limits
    }

    /// The status-line `rate_limits` shape, so limits from any source save the same way.
    var rateLimitsJSON: [String: Any] {
        var out: [String: Any] = [:]
        if let w = fiveHour { out["five_hour"] = ["used_percentage": w.used, "resets_at": w.resetsAt.timeIntervalSince1970] }
        if let w = weekly { out["seven_day"] = ["used_percentage": w.used, "resets_at": w.resetsAt.timeIntervalSince1970] }
        return out
    }

    /// Drops windows that have already reset (their numbers are stale).
    func current(at now: Date = Date()) -> PlanLimits {
        PlanLimits(fiveHour: fiveHour.flatMap { $0.resetsAt > now ? $0 : nil },
                   weekly: weekly.flatMap { $0.resetsAt > now ? $0 : nil }, updatedAt: updatedAt)
    }

    /// "10:50p" today, "Wed" another day; wide: "10:50 PM" / "Wed 1:30 AM".
    static func resetText(_ d: Date, wide: Bool, now: Date = Date(), calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        let sameDay = calendar.isDate(d, inSameDayAs: now)
        if wide {
            f.dateFormat = sameDay ? "h:mm a" : "EEE h:mm a"
            return f.string(from: d)
        }
        f.dateFormat = sameDay ? "h:mma" : "EEE"
        let s = f.string(from: d)
        return sameDay ? String(s.dropLast()).lowercased() : s   // "10:50PM" → "10:50p"
    }

    /// Blue, amber at 75 %, red at 90 %.
    static func color(_ used: Double) -> NSColor {
        used >= 90 ? NSColor(srgbRed: 0.89, green: 0.29, blue: 0.29, alpha: 1)
            : used >= 75 ? NSColor(srgbRed: 0.94, green: 0.62, blue: 0.15, alpha: 1)
            : NSColor(srgbRed: 0.36, green: 0.55, blue: 0.94, alpha: 1)
    }
}

/// One limit as a tiny meter: "5h 30% · 10:50p" over a thin coloured bar.
final class LimitMeterView: NSView {
    private let title: String
    private let wide: Bool
    private var limit: PlanLimits.Window?
    /// Tap the meter (e.g. the 5h meter on Claude's bar opens the Usage view, and back).
    var onTap: (() -> Void)?

    init(title: String, wide: Bool, width: CGFloat? = nil) {
        self.title = title
        self.wide = wide
        super.init(frame: .zero)
        allowedTouchTypes = [.direct]
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width ?? (wide ? 150 : 92)),
            heightAnchor.constraint(equalToConstant: 30),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func touchesEnded(with event: NSEvent) { if !TouchGate.blocked(event) { onTap?() } }
    override func mouseUp(with event: NSEvent) { onTap?() }

    func update(_ w: PlanLimits.Window?, stale: Bool = false) {
        limit = w
        isHidden = w == nil
        alphaValue = stale ? 0.45 : 1
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let w = limit else { return }
        let pct = Int(w.used.rounded())
        let reset = PlanLimits.resetText(w.resetsAt, wide: wide)
        let text = NSMutableAttributedString(string: "\(title) ", attributes: [
            .font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor(white: 0.66, alpha: 1)])
        text.append(NSAttributedString(string: "\(pct)%", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold), .foregroundColor: NSColor.white]))
        text.append(NSAttributedString(string: " · \(reset)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: NSColor(white: 0.66, alpha: 1)]))
        text.draw(at: NSPoint(x: 0, y: 5))
        let track = NSRect(x: 0, y: 20, width: bounds.width, height: 4)
        NSColor(white: 0.17, alpha: 1).setFill()
        NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        PlanLimits.color(w.used).setFill()
        let fillWidth = max(4, track.width * CGFloat(min(100, w.used) / 100))
        NSBezierPath(roundedRect: NSRect(x: 0, y: 20, width: fillWidth, height: 4), xRadius: 2, yRadius: 2).fill()
    }
}
