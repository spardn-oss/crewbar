import AppKit

/// A small window that walks you through live plan limits in three steps, ticking
/// each one off by itself: turn it on, sign in to Claude Code, allow CrewBar to
/// read that login. Opened from the Usage button (when not set up) or the menu bar.
final class UsageSetupWindow: NSObject, NSWindowDelegate {
    struct Hooks {
        var isOn: () -> Bool
        var turnOn: () -> Void
        var signedIn: (@escaping (Bool) -> Void) -> Void   // asks `claude auth status`
        var openLogin: () -> Void
        var checkNow: () -> Void
        var limits: () -> PlanLimits
        var lastProblem: () -> String?
    }

    private let hooks: Hooks
    private var window: NSWindow?
    private var timer: Timer?
    private var signedIn = false
    private var rows: [(icon: NSTextField, detail: NSTextField, button: NSButton)] = []
    private let doneLabel = NSTextField(labelWithString: "")

    init(hooks: Hooks) { self.hooks = hooks }

    func show() {
        if window == nil { build() }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate(); timer = nil
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 330),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Set up live usage"
        w.isReleasedWhenClosed = false
        w.delegate = self

        let title = NSTextField(labelWithString: "Your plan limits on the Touch Bar")
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        let sub = NSTextField(wrappingLabelWithString:
            "Shows your 5-hour and weekly usage, refreshed by itself every 5 minutes. Three steps; each ticks off on its own.")
        sub.textColor = .secondaryLabelColor

        let steps: [(String, String, String, Selector)] = [
            ("Turn on live usage", "Off until you turn it on.", "Turn on", #selector(stepOn)),
            ("Sign in to Claude Code", "Opens Terminal and a browser page: click Authorize, copy the code, paste it in Terminal, press Return.", "Sign in…", #selector(stepLogin)),
            ("Allow CrewBar to read the login", "macOS asks once (and again after a CrewBar update): enter your Mac password, click Always Allow.", "Allow…", #selector(stepAllow)),
        ]
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 20, right: 22)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(sub)
        for (i, step) in steps.enumerated() {
            let icon = NSTextField(labelWithString: "\(i + 1)")
            icon.font = .monospacedDigitSystemFont(ofSize: 15, weight: .bold)
            icon.alignment = .center
            icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
            let name = NSTextField(labelWithString: step.0)
            name.font = .systemFont(ofSize: 13, weight: .semibold)
            let detail = NSTextField(wrappingLabelWithString: step.1)
            detail.font = .systemFont(ofSize: 11.5)
            detail.textColor = .secondaryLabelColor
            detail.preferredMaxLayoutWidth = 270
            let text = NSStackView(views: [name, detail])
            text.orientation = .vertical
            text.alignment = .leading
            text.spacing = 2
            let button = NSButton(title: step.2, target: self, action: step.3)
            button.bezelStyle = .rounded
            let row = NSStackView(views: [icon, text, NSView(), button])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 10
            row.widthAnchor.constraint(equalToConstant: 416).isActive = true
            stack.addArrangedSubview(row)
            rows.append((icon, detail, button))
        }
        doneLabel.font = .systemFont(ofSize: 13, weight: .medium)
        stack.addArrangedSubview(doneLabel)
        w.contentView = stack
        window = w
    }

    private func refresh() {
        let on = hooks.isOn()
        let limits = hooks.limits().current()
        let live = on && !limits.isEmpty && limits.updatedAt.map { Date().timeIntervalSince($0) < 3600 } == true
        hooks.signedIn { [weak self] ok in self?.signedIn = ok; self?.paint(on: on, live: live, limits: limits) }
        paint(on: on, live: live, limits: limits)
    }

    private func paint(on: Bool, live: Bool, limits: PlanLimits) {
        guard rows.count == 3 else { return }
        let done = [on, signedIn || live, live]
        for (i, r) in rows.enumerated() {
            r.icon.stringValue = done[i] ? "✓" : "\(i + 1)"
            r.icon.textColor = done[i] ? .systemGreen : .labelColor
            r.button.isEnabled = !done[i] && (i == 0 || done[i - 1])
        }
        if live {
            let five = limits.fiveHour.map { "5-hour \(Int($0.used.rounded()))%" } ?? ""
            let week = limits.weekly.map { "weekly \(Int($0.used.rounded()))%" } ?? ""
            doneLabel.stringValue = "✓ All set: " + [five, week].filter { !$0.isEmpty }.joined(separator: " · ") + " — it's on your Touch Bar."
            doneLabel.textColor = .systemGreen
        } else if let problem = hooks.lastProblem(), on {
            doneLabel.stringValue = problem
            doneLabel.textColor = .secondaryLabelColor
        } else {
            doneLabel.stringValue = ""
        }
    }

    @objc private func stepOn() { hooks.turnOn(); refresh() }
    @objc private func stepLogin() { hooks.openLogin() }
    @objc private func stepAllow() { hooks.checkNow(); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.refresh() } }
}
