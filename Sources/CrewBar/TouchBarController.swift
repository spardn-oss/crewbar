import AppKit

/// Owns what's on the Touch Bar. One bar, four rows that cross-fade:
///
///   working:     [esc] [Clawd ~~~>] [work map strip] [Shell · make test / running 3.2s · 11 steps] [5h 30%]
///   steps:       [esc] [Clawd]      [‹ map] [Files Edit x.swift · 1.2s] [Shell make test · 2.6s] …
///   idle:        [esc] [Clawd]      [5h 30%] [week 62%] [ctx 515k · out 292k]   [skills…]
///   permission:  [esc] [Clawd ?]    [message…]  [✓ Allow once] [∞ Hold: always] [✕ Reject]
///   ask (in another app): [esc] [Clawd ?] [Claude needs you: Use Bash?]   [Go to Claude]
///   pack:        [esc] [Mochi 🍿]   Netflix   [⏪10] [⏯] [10⏩] [🔉] [🔊] [⤢]   (Claude working: Clawd peeks in at the end)
///   desktop:     [esc] [Kiki|perch Mochi|cushion Hoot|tree Clawd|desk Pip|shop Bao|chai Bolt|dock]
///   home:        [esc] [Clawd]      🔋 82% · CPU 12%       [Focus 25m] [Open terminal]
///
/// Tap Clawd to pet it; hold it to start or stop a focus session.
/// Presented system-modally via SystemModalTouchBar (see that file).
final class TouchBarController: NSObject, NSTouchBarDelegate {
    struct ClaudeState: Equatable {
        var look: Sessions.Look
        var tool: String?
        var turnStart: Date?
        var permission: String?
        var limits = PlanLimits()
        var work = WorkLog()
        var question: HookEvent.ToolInput.Question? = nil
        /// The Claude app (terminal / desktop) is in front, so keys reach it.
        var inClaudeApp = true
        /// "Claude finished" when shown from another app, else nil.
        var note: String? = nil
        /// Shown on request over another app's bar: the app to go back to ("WhatsApp").
        var backTo: String? = nil
        /// The session's full name, shown in full when it finishes or needs you.
        var sessionName: String? = nil
    }

    /// The everyday side: which pack (if any), Clawd's mood, and whether
    /// Claude wants you back in the terminal.
    struct EverydayState: Equatable {
        var pack: AppPack?
        var mood: ClawdView.Mood
        var focusLeft: CGFloat
        var status: String
        var claudeAlert: String?       // "Claude needs you" / "Claude finished"
        var focusRunning: Bool
        var hasSession: Bool
        var limits = PlanLimits()
        /// Set while Claude works and you're in a pack app: Clawd shows that work.
        var claude: Sessions.Look? = nil
        /// That session's full name, shown when Clawd peeks in.
        var claudeName: String? = nil
        /// Battery %, shown when Bolt finishes charging up.
        var battery: Int? = nil
    }

    enum Content: Equatable {
        case claude(ClaudeState)
        case everyday(EverydayState)
        /// The desktop: the whole cast on one wide scene. `busy`: Claude is working.
        case town(busy: Bool)
    }

    var onAnswered: (() -> Void)?       // a permission button was tapped
    var onOpenTerminal: (() -> Void)?     // also "Go to Claude"
    var onIgnorePrompt: (() -> Void)?     // "Ignore": hide this waiting prompt until Claude asks something new
    var onToggleFocus: (() -> Void)?
    /// In an app's own bar: "show me Claude instead" / back to the app's buttons.
    var onShowClaude: (() -> Void)?
    var onBackToApp: (() -> Void)?

    private var config: Config
    private let usageTracker: UsageTracker
    private var presentedBar: NSTouchBar?
    private var content: Content?
    private var trayItem: NSTouchBarItem.Identifier?

    let clawd = ClawdView(frame: NSRect(x: 0, y: 0, width: 104, height: 30))
    private let town = TownView(frame: NSRect(x: 0, y: 0, width: TownView.width, height: TownView.height))
    private var presentedTown = false
    /// Tap a character 6 times fast: its tantrum plays across the whole row.
    private let tantrum = TantrumView()
    /// New-message messengers fly over whichever bar is up (the main row, or the desktop town).
    let messenger = MessengerView()
    private var focusRunning = false
    private var lastTantrum: TantrumView.Kind?
    private weak var mainHost: NSView?
    static let rowWidth: CGFloat = 450
    private let statusLabel = NSTextField(labelWithString: "")
    private let messageLabel = NSTextField(labelWithString: "")
    private let packName = NSTextField(labelWithString: "")
    private let homeStatus = NSTextField(labelWithString: "")
    private let idleRow = NSStackView()
    private let permissionRow = NSStackView()
    private let packRow = NSStackView()
    private let homeRow = NSStackView()
    private let allowButton = CrewButton(title: "Allow once", symbol: "checkmark", style: .primary)
    private let alwaysButton = CrewButton(title: "Hold: always", symbol: "infinity")
    private let rejectButton = CrewButton(title: "Reject", symbol: "xmark", style: .danger)
    private let focusButton = CrewButton(title: "", symbol: "timer", tint: NSColor(hex: "#e24b4a"), style: .chip, tight: true)
    private let terminalButton = CrewButton(title: "", symbol: "terminal", style: .chip, tight: true)
    private let getLimitsButton = CrewButton(title: "Usage", symbol: "arrow.up.right.square", tint: NSColor(hex: "#f0b45a"), style: .chip, tight: true)
    var onGetLimits: (() -> Void)?
    var onUsageOpened: (() -> Void)?
    private var packButtons: [NSView] = []
    private weak var hostWidth: NSLayoutConstraint?
    /// The front browser tab's title (set by the app), for the seek dial's show name.
    var pageTitle: String?
    /// The video bar: Mochi and her popcorn need only a slim slot, so the row (the seek dial) gets the rest.
    private func slimFor(_ c: Content) {
        let on: Bool = { if case .everyday(let e) = c, e.pack?.kind == .video { return true }; return false }()
        clawd.narrow = on
        hostWidth?.constant = Self.rowWidth + (on ? Self.slimRoom : 0)
    }
    private var slimExtra: CGFloat { clawd.narrow ? Self.slimRoom : 0 }
    static let slimRoom: CGFloat = 46   // what the slim character gives up (104 → 58)
    private weak var packDial: SeekDial?
    private var packAlert = CrewButton(title: "", style: .primary)
    private let fiveHourMeter = LimitMeterView(title: "5h", wide: false)
    private let weeklyMeter = LimitMeterView(title: "week", wide: false)
    private let homeFiveHour = LimitMeterView(title: "5 hour", wide: true, width: 125)
    private let homeWeekly = LimitMeterView(title: "weekly", wide: true, width: 125)
    // The Usage view: tap Usage on the bar to see both limits (or the live page).
    private let usageRow = NSStackView()
    private let usageFiveHour = LimitMeterView(title: "5 hour", wide: true, width: 125)
    private let usageWeekly = LimitMeterView(title: "weekly", wide: true, width: 125)
    private let usageAge = NSTextField(labelWithString: "")
    private let usageUnknown = NowView(frame: .zero)
    private let usageBack = CrewButton(title: "", symbol: "chevron.left", style: .chip, tight: true)
    private let usageLive = CrewButton(title: "Live", symbol: "arrow.up.right.square", tint: NSColor(hex: "#f0b45a"), style: .chip, tight: true)
    private let usageTerminal = CrewButton(title: "Set up", symbol: "wand.and.stars", tint: NSColor(hex: "#f0b45a"), style: .chip, tight: true)
    private let usageButton = CrewButton(title: "Usage", symbol: "gauge.with.needle", tint: NSColor(hex: "#f0b45a"), style: .chip, tight: true)
    private var showingUsage = false
    private var usageTimer: Timer?
    private var lastLimits = PlanLimits()
    static let usagePage = URL(string: "https://claude.ai/settings/usage")!
    private var skillButtons: [CrewButton] = []
    /// Skill chips type into the front app, so they only show when that's Claude.
    private var skillsAllowed = true
    private var shownPackName: String?
    private var shownPackBase: String?
    private var packFlipped = false
    private var shownAlert: String?
    private var focusShownRunning = false
    private var clock: Timer?
    private let workRow = NSStackView()
    private let logRow = NSStackView()
    private let askRow = NSStackView()
    private let workStrip = WorkStripView(frame: .zero)
    private let nowView = NowView(frame: .zero)
    private let workFiveHour = LimitMeterView(title: "5h", wide: false)
    private let askNow = NowView(frame: .zero)
    private let goButton = CrewButton(title: "Go to Claude", symbol: "arrow.uturn.backward", style: .primary)
    private let ignoreButton = CrewButton(title: "Ignore", symbol: "eye.slash", style: .chip, tight: true)
    private var ignoreWord = "Ignore"
    private let backButton = CrewButton(title: "map", symbol: "chevron.left", style: .chip, tight: true)
    private var logChips: [CrewButton] = []
    private var showingLog = false
    private var logTimer: Timer?
    /// Claude working while you're in an app: Clawd climbs up at the end of its bar.
    private let peek = PeekView(frame: NSRect(x: 0, y: 0, width: PeekView.width, height: 30))
    private let workBack = CrewButton(title: "", symbol: "chevron.left", style: .chip, tight: true)
    private let idleBack = CrewButton(title: "", symbol: "chevron.left", style: .chip, tight: true)
    private let questionRow = NSStackView()
    private let questionLabel = NSTextField(labelWithString: "")
    private var optionButtons: [CrewButton] = []
    private var shownQuestion: HookEvent.ToolInput.Question?
    private let questionGoButton = CrewButton(title: "Go to Claude", symbol: "arrow.uturn.backward", style: .primary)

    init(config: Config, usageTracker: UsageTracker) {
        self.config = config
        self.usageTracker = usageTracker
        super.init()
        buildRows()
        usageTracker.onUpdate = { [weak self] in self?.refreshStatus() }
        clawd.onLongPress = { [weak self] in self?.onToggleFocus?() }
        clawd.onTantrum = { [weak self] _ in
            guard let self = self else { return }
            let k = TantrumView.random(after: self.lastTantrum)   // a different one every time
            self.lastTantrum = k
            self.tantrum.start(k)
        }
        messenger.partner = { [weak self] in self.map { Self.castName($0.clawd.mood) } ?? "friend" }
        messenger.mayShow = { [weak self] in
            guard let self = self else { return false }
            if Date().timeIntervalSince(AppDelegate.lastKeyAt) < 3 || self.focusRunning || self.quiet { return false }   // typing / focusing / Quiet
            if case .claude(let c)? = self.content, c.permission != nil || c.question != nil { return false } // never over a prompt
            return true
        }
        tantrum.targets = { [weak self] in
            guard let self = self, let c = self.content else { return [] }
            return self.row(for: c).arrangedSubviews.filter { !$0.isHidden }
        }
    }

    // MARK: - Presenting

    /// `trayItem`: the Control Strip item to tuck this bar into when closed.
    func show(_ new: Content, trayItem: NSTouchBarItem.Identifier? = nil) {
        let oldRow = content.map(row(for:))
        let wasAsking = { if case .claude(let c)? = content { return c.permission != nil }; return false }()
        let homeNow: Bool = { if case .everyday(let e) = new { return e.pack == nil }; return false }()
        let packNow: Bool = { if case .everyday(let e) = new { return e.pack != nil }; return false }()
        if !homeNow { showingQuick = false; quickTimer?.invalidate() }   // the Quick page belongs to the home bar
        if !packNow {   // leaving an app: it starts on its first page next time
            if packFlipped { packFlipped = false; shownPackName = nil }
            shownPackBase = nil
        }
        content = new

        switch new {
        case .claude(let c):
            lastLimits = c.limits
            let stale = c.limits.isStale()
            fiveHourMeter.update(c.limits.fiveHour, stale: stale)
            weeklyMeter.update(c.limits.weekly, stale: stale)
            workFiveHour.update(c.limits.fiveHour, stale: stale)
            workStrip.update(c.work)
            // Two lines: the session's full name, then what happened.
            askNow.update(top: c.sessionName ?? "Claude",
                          bottom: c.permission.map { "Needs you: " + Self.shortPrompt($0) } ?? c.note ?? "Needs you",
                          busy: c.permission != nil)
            goButton.glowing = c.permission != nil
            // Ignore a waiting prompt; Close a "Finished ✓" bar.
            ignoreButton.isHidden = c.permission == nil && c.note == nil
            let word = c.permission != nil ? "Ignore" : "Close"
            if word != ignoreWord { ignoreWord = word; ignoreButton.reset(title: word) }
            if showingLog { fillLogRow(c.work) }
            if let q = c.question { fillQuestionRow(q, canAnswer: c.inClaudeApp) }
            skillsAllowed = c.inClaudeApp && !config.minimal
            for b in [workBack, idleBack] {
                b.isHidden = c.backTo == nil
                if let app = c.backTo { b.reset(title: Self.short(app, 12)) }
            }
            // With the back chip shown the work row is full; the strip % and the
            // Control Strip already show usage, so the meter steps aside.
            if c.backTo != nil { workFiveHour.isHidden = true }
            fitIdleRow()
            clawd.mood = c.look.mood
            clawd.workingHard = c.look.hard
            messageLabel.stringValue = c.permission.map(Self.shortPrompt) ?? ""
            if c.permission != nil, !wasAsking {
                for b in [allowButton, alwaysButton, rejectButton] { b.reset() }
                allowButton.glowing = true
            }
        case .everyday(let e):
            focusRunning = e.focusRunning
            lastLimits = e.limits
            // The app keeps its own character (Kiki, Hoot…); Claude's work shows on the ✨ chip
            // and the Control Strip Clawd.
            clawd.mood = e.mood
            clawd.logo = e.pack?.logo
            clawd.workingHard = false
            clawd.focusLeft = e.focusLeft
            clawd.batteryPercent = e.battery
            homeStatus.stringValue = e.status
            let stale = e.limits.isStale()
            homeFiveHour.update(e.limits.fiveHour, stale: stale)
            homeWeekly.update(e.limits.weekly, stale: stale)
            homeStatus.textColor = stale ? NSColor(srgbRed: 0.94, green: 0.62, blue: 0.15, alpha: 1) : .secondaryLabelColor
            getLimitsButton.isHidden = !e.limits.isEmpty   // once the % is on the bar, no need
            if e.focusRunning != focusShownRunning {
                focusShownRunning = e.focusRunning
                focusButton.reset()
                if e.focusRunning { focusButton.flash("", symbol: "stop.fill", color: NSColor(white: 0.24, alpha: 1), tappable: true) }
            }
            terminalButton.isHidden = !e.hasSession
            if let pack = e.pack {
                fillPackRow(pack, alert: e.claudeAlert)
                peek.isHidden = e.claude == nil
                if let look = e.claude { peek.update(name: e.claudeName ?? "Claude", mood: look.mood, hard: look.hard,
                                                     usage: e.limits.current().fiveHour?.used) }
                fitPackRow()
            }
            terminalButton.glowing = e.claudeAlert != nil
        case .town(let busy):
            town.busy = busy
        }
        refreshStatus()
        updateClock()

        let newRow = row(for: new)
        let isTown: Bool = { if case .town = new { return true }; return false }()
        slimFor(new)
        // The messenger lives in one view at a time: follow the bar that's on screen.
        if let host = isTown ? town : mainHost, messenger.superview !== host { pin(messenger, in: host) }
        if presentedBar == nil || trayItem != self.trayItem || isTown != presentedTown {
            tearDown()
            setVisible(newRow, from: nil)
            let bar = NSTouchBar()
            bar.delegate = self
            // The desktop scene takes the Clawd slot and the main row together (same total width).
            bar.defaultItemIdentifiers = isTown ? [.escKey, .town] : [.escKey, .clawd, .main]
            SystemModalTouchBar.present(bar, trayItem: trayItem)
            presentedBar = bar
            presentedTown = isTown
            self.trayItem = trayItem
        } else if oldRow !== newRow {
            setVisible(newRow, from: oldRow)
        }
    }

    func dismiss() {
        tearDown()
        clock?.invalidate(); clock = nil
        content = nil
    }

    private func tearDown() {
        if let bar = presentedBar {
            SystemModalTouchBar.dismiss(bar)
            presentedBar = nil
        }
    }

    var isShowing: Bool { presentedBar != nil }

    /// macOS may quietly tuck our bar away when another app comes forward, while
    /// we still think it's up. On an app switch, close it for real so the next
    /// `show` presents it again instead of only swapping rows.
    func appSwitched() {
        tearDown()
    }

    /// Claude moods that mean "working right now".
    static let busyMoods: Set<ClawdView.Mood> = [.thinking, .researching, .editing, .running, .skills, .agents, .compacting]

    private func row(for c: Content) -> NSStackView {
        switch c {
        case .claude(let s):
            if s.question != nil { return questionRow }
            if s.permission != nil { return s.inClaudeApp ? permissionRow : askRow }
            if showingUsage { return usageRow }
            if s.note != nil { return askRow }
            if showingLog { return logRow }
            return Self.busyMoods.contains(s.look.mood) || s.work.running != nil ? workRow : idleRow
        case .everyday(let e): return showingUsage ? usageRow : showingQuick ? quickRow : e.pack != nil ? packRow : homeRow
        case .town: return homeRow   // not shown: the town bar has no row slot
        }
    }

    private func setVisible(_ show: NSStackView, from hide: NSStackView?) {
        let all = [idleRow, permissionRow, packRow, homeRow, workRow, logRow, askRow, questionRow, usageRow, quickRow]
        guard let hide = hide else {
            for r in all { r.isHidden = r !== show; r.alphaValue = r === show ? 1 : 0 }
            return
        }
        for r in all where r !== show && r !== hide { r.isHidden = true; r.alphaValue = 0 }
        show.isHidden = false
        show.alphaValue = 0
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            show.animator().alphaValue = 1
            hide.animator().alphaValue = 0
        }, completionHandler: { if hide.alphaValue == 0 { hide.isHidden = true } })
    }

    // MARK: - Status text

    private func refreshStatus() {
        guard case .claude(let state)? = content else { return }
        let look = state.look
        // The work map's two lines.
        let ctx = config.showUsage && usageTracker.contextTokens > 0 ? " · ctx " + UsageTracker.compact(usageTracker.contextTokens) : ""
        let n = state.work.steps.filter { $0.station != .you }.count
        let stepsText = n == 1 ? "1 step" : "\(n) steps"
        // Line 1: the session's full name. Line 2: the step in hand.
        let name = state.sessionName ?? "Claude"
        if let r = state.work.running {
            nowView.update(top: name,
                           bottom: "● \(r.station.rawValue) · \(r.label) · "
                               + String(format: "%.1fs · ", Date().timeIntervalSince(r.at)) + stepsText + ctx, busy: true)
        } else {
            let turn = state.turnStart.map { s -> String in
                let secs = Int(Date().timeIntervalSince(s)); return String(format: " · turn %d:%02d", secs / 60, secs % 60)
            } ?? ""
            nowView.update(top: name, bottom: (look.mood == .thinking ? "thinking…" : look.mood.rawValue + "…")
                               + turn + " · " + stepsText + ctx, busy: false)
        }
        let busy: Set<ClawdView.Mood> = [.thinking, .researching, .editing, .running, .skills, .agents, .compacting]
        if busy.contains(look.mood) {
            var parts = [look.hard ? "working hard" : look.mood.rawValue]
            if let tool = state.tool, look.mood != .thinking { parts.append(Self.shortTool(tool)) }
            if let start = state.turnStart {
                let secs = Int(Date().timeIntervalSince(start))
                parts.append(String(format: "%d:%02d", secs / 60, secs % 60))
            }
            if config.showUsage, usageTracker.contextTokens > 0 {
                parts.append("ctx " + UsageTracker.compact(usageTracker.contextTokens))
            }
            statusLabel.stringValue = parts.joined(separator: " · ")
        } else if look.mood == .sleeping {
            statusLabel.stringValue = "z z z"
        } else {
            statusLabel.stringValue = config.showUsage ? usageTracker.summary : ""
        }
    }

    /// "Claude needs your permission to use Bash" → "Use Bash?" (the bar has little room).
    static func shortPrompt(_ message: String) -> String {
        let prefix = "Claude needs your permission to use "
        guard message.hasPrefix(prefix) else { return message }
        return "Use \(shortTool(String(message.dropFirst(prefix.count))))?"
    }

    /// Shortens text for a chip so a row can't outgrow the bar ("Weekly report rev…").
    static func short(_ s: String, _ n: Int) -> String { s.count > n ? String(s.prefix(n - 1)) + "…" : s }

    /// "mcp__github__create_issue" → "github"
    static func shortTool(_ tool: String) -> String {
        guard tool.hasPrefix("mcp__") else { return tool }
        return tool.split(separator: "_", omittingEmptySubsequences: true).dropFirst().first.map(String.init) ?? tool
    }

    /// Ticks the turn timer once a second, only while Claude is busy.
    private func updateClock() {
        var ticking = false
        if case .claude(let s)? = content { ticking = s.turnStart != nil || s.work.running != nil }
        if ticking, clock == nil {
            clock = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refreshStatus() }
        } else if !ticking {
            clock?.invalidate(); clock = nil
        }
    }

    // MARK: - Layout

    private func styleLabel(_ l: NSTextField, mono: Bool = false) {
        l.font = mono ? .monospacedDigitSystemFont(ofSize: 12, weight: .regular) : .systemFont(ofSize: 12, weight: .medium)
        l.textColor = .secondaryLabelColor
        l.lineBreakMode = .byTruncatingTail
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    /// The shortcut buttons, at the end of the idle row.
    private func addSkillButtons() {
        for skill in config.skills {
            let b = CrewButton(title: skill.title, symbol: skill.icon,
                                tint: skill.color.flatMap { NSColor(hex: $0) }, style: .chip)
            b.onTap = { [weak b] in
                KeySender.type(skill.send, pressReturn: true)
                b?.flash("Sent", symbol: "return", color: NSColor(white: 0.24, alpha: 1))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { b?.reset() }
            }
            idleRow.addArrangedSubview(b)
            skillButtons.append(b)
        }
    }

    /// New settings, in place: the shortcut buttons are rebuilt; everything else is read on the next refresh.
    func apply(_ new: Config) {
        let skillsChanged = new.skills != config.skills
        config = new
        if skillsChanged {
            skillButtons.forEach { $0.removeFromSuperview() }
            skillButtons = []
            addSkillButtons()
            fitIdleRow()
        }
        refreshStatus()
    }

    private func buildRows() {
        styleLabel(statusLabel, mono: true)
        styleLabel(packName)
        styleLabel(homeStatus, mono: true)

        idleRow.addArrangedSubview(idleBack)
        idleRow.addArrangedSubview(fiveHourMeter)
        idleRow.addArrangedSubview(weeklyMeter)
        idleRow.addArrangedSubview(statusLabel)
        idleRow.addArrangedSubview(spacer())
        addSkillButtons()

        messageLabel.font = .systemFont(ofSize: 13)
        messageLabel.textColor = .white
        messageLabel.lineBreakMode = .byTruncatingTail
        messageLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        allowButton.onTap = { [weak self] in
            KeySender.type("1")
            self?.allowButton.flash("Allowed")
            self?.answeredSoon()
        }
        // Always-allow is permanent, so it needs a deliberate 0.7 s hold.
        alwaysButton.holdDuration = 0.7
        alwaysButton.onTap = { [weak self] in
            KeySender.type("2")
            self?.alwaysButton.flash("Always")
            self?.answeredSoon()
        }
        rejectButton.onTap = { [weak self] in
            KeySender.tap(KeySender.escape)
            self?.rejectButton.shake()
            self?.rejectButton.flash("Rejected", symbol: "xmark",
                                     color: NSColor(srgbRed: 0.45, green: 0.15, blue: 0.12, alpha: 1))
            self?.answeredSoon()
        }
        for v in [messageLabel, spacer(), allowButton, alwaysButton, rejectButton] { permissionRow.addArrangedSubview(v) }

        focusButton.onTap = { [weak self] in self?.onToggleFocus?() }
        terminalButton.onTap = { [weak self] in self?.onOpenTerminal?() }
        // Home bar: your live usage page, one tap away (no login or setup needed).
        getLimitsButton.onTap = { [weak self] in self?.onGetLimits?() }   // shown only while not set up
        setUpQuickRow()
        for v in [homeFiveHour, homeWeekly, homeStatus, spacer(), getLimitsButton, quickButton, focusButton, terminalButton] {
            homeRow.addArrangedSubview(v)
        }

        // Working: the work map strip, the step in hand, and the 5-hour limit.
        workStrip.onTap = { [weak self] in self?.toggleLog() }
        workBack.onTap = { [weak self] in self?.onBackToApp?() }
        idleBack.onTap = { [weak self] in self?.onBackToApp?() }
        peek.onTap = { [weak self] in self?.onShowClaude?() }
        for v in [workBack, workStrip, nowView, workFiveHour] as [NSView] { workRow.addArrangedSubview(v) }
        workStrip.isHidden = config.minimal   // minimal: just the session, what it's doing, and usage

        // Tapped strip: the last steps, newest first.
        backButton.onTap = { [weak self] in self?.toggleLog() }
        logRow.addArrangedSubview(backButton)

        // In another app: say what Claude needs and offer to go back to it (no key presses here).
        goButton.onTap = { [weak self] in self?.onOpenTerminal?() }
        ignoreButton.onTap = { [weak self] in self?.onIgnorePrompt?() }
        for v in [askNow, ignoreButton, goButton] as [NSView] { askRow.addArrangedSubview(v) }
        // .fill + hugging buttons: the name takes the rest, the buttons stay at the right edge. In gravity
        // mode only a priority-250 hug held them there, so with an empty name the row could pack left.
        askRow.distribution = .fill
        // The prompt text gives way first; the two buttons keep their full width.
        for b in [ignoreButton, goButton] { b.setContentCompressionResistancePriority(.required, for: .horizontal); b.setContentHuggingPriority(.required, for: .horizontal) }

        questionLabel.font = .systemFont(ofSize: 12, weight: .medium)
        questionLabel.textColor = .white
        questionLabel.lineBreakMode = .byTruncatingTail
        questionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // Usage view.
        usageAge.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        usageAge.textColor = .secondaryLabelColor
        usageBack.onTap = { [weak self] in self?.toggleUsage() }
        usageButton.onTap = { [weak self] in self?.toggleUsage() }
        // Tap the 5h meter on Claude's bar for the Usage view; tap a meter there to come back.
        for m in [workFiveHour, fiveHourMeter, usageFiveHour, usageWeekly] { m.onTap = { [weak self] in self?.toggleUsage() } }
        usageLive.onTap = { NSWorkspace.shared.open(Self.usagePage) }
        usageTerminal.onTap = { [weak self] in self?.onGetLimits?() }
        for v in [usageBack, usageFiveHour, usageWeekly, usageAge, usageUnknown, spacer(), usageLive, usageTerminal] as [NSView] {
            usageRow.addArrangedSubview(v)
        }
        idleRow.insertArrangedSubview(usageButton, at: idleRow.arrangedSubviews.firstIndex(where: { $0 is CrewButton && $0 !== idleBack }) ?? idleRow.arrangedSubviews.count)

        for r in [idleRow, permissionRow, packRow, homeRow, workRow, logRow, askRow, questionRow, usageRow, quickRow] { r.orientation = .horizontal; r.spacing = 6 }
    }

    /// Rebuilds the pack's buttons only when the pack changes (Excel → Netflix),
    /// so repeated refreshes don't flicker.
    private func fillPackRow(_ pack: AppPack, alert: String?) {
        if shownPackBase != pack.name { packFlipped = false }   // a new app starts on its first page
        shownPackBase = pack.name
        let key = pack.name + (packFlipped ? "·2" : "")
        if shownPackName != key {
            shownPackName = key
            for v in packRow.arrangedSubviews { packRow.removeArrangedSubview(v); v.removeFromSuperview() }
            packName.stringValue = pack.name
            packRow.addArrangedSubview(packName)
            // A video bar's seek dial stretches into the free room instead of an empty gap.
            let hasDial = pack.buttons.contains { if case .seek = $0.action { return true }; return false } && !packFlipped
            if !hasDial { packRow.addArrangedSubview(spacer()) }
            packRow.distribution = .fill   // spare room goes to the stretchiest view: the dial, or the spacer
            packButtons = (packFlipped ? pack.page2 ?? pack.buttons : pack.buttons).map { spec -> NSView in
                if case let .seek(back, fwd, secs) = spec.action {
                    let d = SeekDial(back: back, fwd: fwd, secs: secs)
                    d.pageTitle = { [weak self] in self?.pageTitle }
                    // Play shows ▶ when paused, ⏸ when playing; full screen shows "exit" when it is.
                    d.onState = { [weak self] s in
                        guard let self = self else { return }
                        for b in self.packButtons.compactMap({ $0 as? CrewButton }) {
                            if b.identifier?.rawValue == "play" { b.setSymbol(s.paused ? "play.fill" : "pause.fill") }
                            if b.identifier?.rawValue == "full" { b.setSymbol(s.fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }
                        }
                    }
                    packDial = d
                    packRow.addArrangedSubview(d)
                    return d
                }
                let b = CrewButton(title: spec.title, symbol: spec.symbol.isEmpty ? nil : spec.symbol,
                                    tint: spec.tint.flatMap { NSColor(hex: $0) }, style: .chip, tight: true)
                if spec.symbol == "playpause.fill" { b.identifier = .init("play") }
                if spec.symbol == "arrow.up.left.and.arrow.down.right" { b.identifier = .init("full") }
                b.onTap = { [weak self] in
                    defer { self?.packDial?.refreshSoon() }   // the icons catch up with what the press changed
                    switch spec.action {
                    case .keys(let combo): KeySender.press(combo)
                    case .media(let key): KeySender.media(key)
                    case .open(let url): if let u = URL(string: url) { NSWorkspace.shared.open(u) }
                    case .seek: break
                    case .flip:
                        guard let self = self else { return }
                        self.packFlipped.toggle()
                        self.fillPackRow(pack, alert: self.shownAlert)
                    }
                }
                packRow.addArrangedSubview(b)
                return b
            }
            shownAlert = nil
            packRow.addArrangedSubview(peek)
            packAlert = CrewButton(title: "", symbol: "terminal", style: .primary)
            packAlert.onTap = { [weak self] in self?.onOpenTerminal?() }
            packRow.addArrangedSubview(packAlert)
        }
        // Claude wants you: a glowing chip that jumps back to the terminal.
        packAlert.isHidden = alert == nil
        if let alert = alert, alert != shownAlert {
            packAlert.flash(Self.short(alert, 26), symbol: "terminal", color: NSColor(srgbRed: 0.77, green: 0.4, blue: 0.3, alpha: 1), tappable: true)
        }
        shownAlert = alert
        fitPackRow()
    }

    /// The Touch Bar drops an item that's too wide, so when the Claude chip
    /// shows up, hide the pack's last buttons until the row fits again.
    private func fitPackRow() {
        // With Claude peeking in, the app name steps aside to leave room for the buttons.
        packName.isHidden = !peek.isHidden
        var used = (peek.isHidden ? packName.fittingSize.width + 6 : PeekView.width + 6) - slimExtra
            + (packAlert.isHidden ? 0 : packAlert.fittingSize.width + 6)
        for b in packButtons {
            used += b.fittingSize.width + 6
            b.isHidden = used > Self.rowWidth
        }
    }

    /// Claude's multiple-choice question as buttons. In the terminal a tap presses
    /// the option's number key (that's how Claude Code's list is answered); in
    /// another app, or for multi-select, the options are shown with "Go to Claude".
    private func fillQuestionRow(_ q: HookEvent.ToolInput.Question, canAnswer: Bool) {
        let tappable = canAnswer && !(q.multiSelect ?? false)
        guard q != shownQuestion || optionButtons.first.map({ ($0.onTap != nil) != tappable }) == true else { return }
        shownQuestion = q
        for v in questionRow.arrangedSubviews { questionRow.removeArrangedSubview(v); v.removeFromSuperview() }
        questionLabel.stringValue = q.header.map { "\($0): " } .map { $0 + q.question } ?? q.question
        questionRow.addArrangedSubview(questionLabel)
        questionRow.addArrangedSubview(spacer())
        optionButtons = q.options.prefix(9).enumerated().map { i, opt in
            let b = CrewButton(title: "\(i + 1) \(String(opt.label.prefix(18)))", style: i == 0 ? .primary : .chip, tight: true)
            if tappable {
                b.onTap = { [weak self, weak b] in
                    KeySender.press("\(i + 1)")
                    b?.flash("\(i + 1) chosen")
                    self?.answeredSoon()
                }
            }
            return b
        }
        // Keep room for the question text, and for "Go to Claude" when it's needed.
        var used: CGFloat = 110 + (tappable ? 0 : questionGoButton.fittingSize.width + 6)
        for b in optionButtons {
            used += b.fittingSize.width + 6
            if used > Self.rowWidth { break }
            questionRow.addArrangedSubview(b)
        }
        if !tappable {
            questionGoButton.onTap = { [weak self] in self?.onOpenTerminal?() }
            questionRow.addArrangedSubview(questionGoButton)
        }
    }

    /// Tap Usage: the limits (or how to get them) for 10 s, then back.
    private func toggleUsage() {
        showingUsage.toggle()
        usageTimer?.invalidate()
        if showingUsage {
            onUsageOpened?()
            // Not set up yet: the tap opens the setup window right away.
            if lastLimits.current().isEmpty { onGetLimits?() }
            fillUsageRow()
            usageTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
                guard let self = self, self.showingUsage else { return }
                self.toggleUsage()
            }
        }
        guard let c = content else { return }
        let plain = currentPlainRow(c)
        if showingUsage {
            // A prompt on screen keeps the bar; the Usage view waits behind it.
            if row(for: c) === usageRow { setVisible(usageRow, from: plain) }
        } else if plain !== usageRow {
            setVisible(plain, from: usageRow)
        }
    }

    // MARK: - Quick page (home bar): Quiet, Dark, Lock, Screen off

    private let quickRow = NSStackView()
    private let quickButton = CrewButton(title: "", symbol: "switch.2", style: .chip, tight: true)
    private let quietButton = CrewButton(title: "Quiet", symbol: "bell.slash", style: .chip, tight: true)
    private var showingQuick = false
    private var quickTimer: Timer?
    /// Quiet: no messengers on the bar until it's tapped off again.
    private(set) var quiet = false

    private func setUpQuickRow() {
        quickButton.onTap = { [weak self] in self?.toggleQuick() }
        let back = CrewButton(title: "", symbol: "chevron.left", style: .chip, tight: true)
        back.onTap = { [weak self] in self?.toggleQuick() }
        quietButton.onTap = { [weak self] in
            guard let self = self else { return }
            self.quiet.toggle(); self.quietButton.glowing = self.quiet; self.keepQuickOpen()
        }
        let dark = CrewButton(title: "Dark", symbol: "moon", style: .chip, tight: true)
        dark.onTap = { [weak self] in
            // macOS asks once to let CrewBar control System Events; off the main thread so that prompt can't freeze the bar.
            DispatchQueue.global(qos: .userInitiated).async {
                var err: NSDictionary?
                NSAppleScript(source: "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")?.executeAndReturnError(&err)
                if let err = err { NSLog("CrewBar: Dark failed (Automation for System Events off?): \(err)") }
            }
            self?.keepQuickOpen()
        }
        let lock = CrewButton(title: "Hold: lock", symbol: "lock", style: .chip, tight: true)
        lock.holdDuration = 0.5   // a held press, so a brush of the bar never locks the Mac
        lock.onTap = { [weak self] in self?.toggleQuick(); KeySender.press("ctrl+cmd+q") }
        let screen = CrewButton(title: "Screen off", symbol: "display", style: .chip, tight: true)
        screen.onTap = { [weak self] in
            self?.toggleQuick()
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["displaysleepnow"]
            try? p.run()
        }
        for v in [back, quietButton, dark, lock, screen, spacer()] as [NSView] { quickRow.addArrangedSubview(v) }
    }

    /// Tap the switch chip on the home bar: the Quick page for 10 s (each tap there restarts the clock).
    private func toggleQuick() {
        let wasShown = content.map { row(for: $0) === quickRow } ?? false
        showingQuick.toggle()
        if showingQuick { keepQuickOpen() } else { quickTimer?.invalidate() }
        guard let c = content else { return }
        if showingQuick { if row(for: c) === quickRow { setVisible(quickRow, from: currentPlainRow(c)) } }
        else if wasShown { setVisible(row(for: c), from: quickRow) }
    }

    private func keepQuickOpen() {
        quickTimer?.invalidate()
        quickTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            guard let self = self, self.showingQuick else { return }
            self.toggleQuick()
        }
    }

    /// The row the bar would show without the Usage view.
    private func currentPlainRow(_ c: Content) -> NSStackView {
        let was = (showingUsage, showingQuick)
        showingUsage = false; showingQuick = false
        defer { (showingUsage, showingQuick) = was }
        return row(for: c)
    }

    private func fillUsageRow() {
        let lim = lastLimits.current()
        let known = !lim.isEmpty
        let stale = lim.isStale()
        usageFiveHour.update(lim.fiveHour, stale: stale)
        usageWeekly.update(lim.weekly, stale: stale)
        usageAge.isHidden = !known
        usageAge.stringValue = lim.updatedAt.map { PlanLimits.ageText($0).replacingOccurrences(of: "updated ", with: "") } ?? ""
        usageAge.textColor = stale ? NSColor(srgbRed: 0.94, green: 0.62, blue: 0.15, alpha: 1) : .secondaryLabelColor
        usageUnknown.isHidden = known
        usageUnknown.update(top: "Plan limits not set up yet", bottom: "Set up shows them here (3 quick steps)", busy: false)
        usageLive.reset(title: known ? "Live" : "Open usage")
        usageTerminal.isHidden = known
    }

    /// Tap the strip: show the last steps for a while, then go back to the map.
    private func toggleLog() {
        showingLog.toggle()
        logTimer?.invalidate()
        if showingLog {
            logTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
                guard let self = self, self.showingLog else { return }
                self.toggleLog()
            }
        }
        guard let c = content else { return }
        if case .claude(let s) = c, showingLog { fillLogRow(s.work) }
        let target = row(for: c)
        setVisible(target, from: showingLog ? workRow : logRow)
    }

    private func fillLogRow(_ work: WorkLog) {
        for b in logChips { logRow.removeArrangedSubview(b); b.removeFromSuperview() }
        var used = backButton.fittingSize.width + 6
        logChips = []
        for s in work.steps.reversed() where s.station != .you {
            let time = s.status == .running ? "…" : s.status == .failed ? "failed" : String(format: "%.1fs", s.seconds)
            let tint: NSColor = s.status == .running ? NSColor(srgbRed: 0.94, green: 0.71, blue: 0.35, alpha: 1)
                : s.status == .failed ? NSColor(srgbRed: 0.94, green: 0.27, blue: 0.27, alpha: 1)
                : NSColor(srgbRed: 0.85, green: 0.65, blue: 0.37, alpha: 1)
            let b = CrewButton(title: "\(String(s.label.prefix(16))) · \(time)", symbol: s.station.symbol,
                                tint: tint, style: .chip, tight: true)
            used += b.fittingSize.width + 6
            if used > Self.rowWidth { break }
            logRow.addArrangedSubview(b)
            logChips.append(b)
        }
    }

    /// Limit meters come first; skill chips that no longer fit hide from the end.
    private func fitIdleRow() {
        var used: CGFloat = 140 + usageButton.fittingSize.width + 6   // status text ("ctx 812k · out 412k") + Usage chip
        if !idleBack.isHidden { used += idleBack.fittingSize.width + 6 }
        for m in [fiveHourMeter, weeklyMeter] where !m.isHidden { used += m.fittingSize.width + 6 }
        for b in skillButtons {
            used += b.fittingSize.width + 6
            b.isHidden = !skillsAllowed || used > Self.rowWidth
        }
    }

    /// Let the button's success morph show for a beat before the row fades out.
    private func answeredSoon() {
        allowButton.glowing = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.onAnswered?() }
    }

    /// Puts the messenger on top of `host`, filling it (it moves between the main row and the town).
    private func pin(_ v: NSView, in host: NSView) {
        v.removeFromSuperview()
        v.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: host.leadingAnchor), v.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            v.topAnchor.constraint(equalTo: host.topAnchor), v.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
    }

    private var swipeStep: CGFloat = 0
    /// One volume / brightness step (the system's own 1/16) per 14 pt of swipe.
    @objc private func swiped(_ g: NSPanGestureRecognizer) {
        TouchGate.swiping()
        if g.state == .began { swipeStep = 0 }
        let x = g.translation(in: g.view).x
        while x - swipeStep >= 14 || swipeStep - x >= 14 {
            let up = x > swipeStep
            swipeStep += up ? 14 : -14
            KeySender.media(g.numberOfTouchesRequired == 2 ? (up ? .volumeUp : .volumeDown) : (up ? .brightnessUp : .brightnessDown))
        }
    }

    /// The character on the bar now, by name, for the messenger's hello.
    static func castName(_ m: ClawdView.Mood) -> String {
        switch m {
        case .watching, .night: return "Mochi"
        case .spreadsheet: return "Benny"
        case .mailing: return "Pip"
        case .chatting, .meeting: return "Kiki"
        case .lowBattery, .charging, .hot: return "Zip"
        case .focus, .focusBreak, .calling: return "Bao"
        case .building: return "Moe"
        case .posing: return "Flo"
        case .wearing: return "Mimi"
        default: return "Clawd"
        }
    }

    private func spacer() -> NSView {
        let v = NSView()
        v.setContentHuggingPriority(.init(1), for: .horizontal)
        return v
    }

    // MARK: - NSTouchBarDelegate

    func touchBar(_ touchBar: NSTouchBar,
                  makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        let item = NSCustomTouchBarItem(identifier: identifier)
        switch identifier {
        case .escKey:
            // The physical Esc disappears under a system-modal bar, so we draw our own.
            let esc = CrewButton(title: "esc", style: .chip)
            esc.onTap = { KeySender.tap(KeySender.escape) }
            item.view = esc
        case .clawd:
            item.view = clawd
        case .town:
            town.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                town.widthAnchor.constraint(equalToConstant: TownView.width),
                town.heightAnchor.constraint(equalToConstant: TownView.height),
            ])
            item.view = town
            pin(messenger, in: town)
        case .main:
            // All rows share one slot and cross-fade.
            let host = NSView()
            for row in [idleRow, permissionRow, packRow, homeRow, workRow, logRow, askRow, questionRow, usageRow, quickRow] {
                row.translatesAutoresizingMaskIntoConstraints = false
                host.addSubview(row)
                NSLayoutConstraint.activate([
                    row.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                    row.trailingAnchor.constraint(equalTo: host.trailingAnchor),
                    row.centerYAnchor.constraint(equalTo: host.centerYAnchor),
                ])
            }
            // On top of every row; touches pass through to the buttons.
            tantrum.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(tantrum)
            pin(messenger, in: host)
            mainHost = host
            NSLayoutConstraint.activate([
                tantrum.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                tantrum.trailingAnchor.constraint(equalTo: host.trailingAnchor),
                tantrum.topAnchor.constraint(equalTo: host.topAnchor),
                tantrum.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            ])
            // Swipe with 2 fingers for volume, 3 for brightness, anywhere on the row.
            for n in [2, 3] {
                let pan = NSPanGestureRecognizer(target: self, action: #selector(swiped(_:)))
                pan.allowedTouchTypes = [.direct]
                pan.numberOfTouchesRequired = n
                host.addGestureRecognizer(pan)
            }
            // A zero frame would otherwise become 0×0 constraints and clip every row.
            host.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                // The space left of the Control Strip is ~640 pt; anything wider and the
                // Touch Bar silently drops the whole item. esc + Clawd + this must fit.
                host.widthAnchor.constraint(equalToConstant: Self.rowWidth + slimExtra),
                host.heightAnchor.constraint(equalToConstant: 30),
            ])
            hostWidth = host.constraints.first { $0.firstAttribute == .width }
            item.view = host
        default:
            return nil
        }
        return item
    }
}

private extension NSTouchBarItem.Identifier {
    static let escKey = Self("dev.crewbar.esc")
    static let clawd = Self("dev.crewbar.clawd")
    static let main = Self("dev.crewbar.main")
    static let town = Self("dev.crewbar.town")
}
