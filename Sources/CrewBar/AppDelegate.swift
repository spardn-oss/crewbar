import AppKit
import os

private let log = Logger(subsystem: "dev.crewbar", category: "bar")

/// Wires everything together:
///  - hook events arrive over the unix socket and update per-session state
///  - terminal in front + a live session → the Claude bar
///  - Excel / Outlook / WhatsApp / a video site or player in front → that app's pack
///  - a small Clawd in the Control Strip everywhere; tap it for the home bar
///  - everyday moods (battery, CPU, mic, night, focus) and Claude alerts
///    while you're in other apps
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config = Config.load()
    private weak var minimalItem: NSMenuItem?
    private let usageTracker = UsageTracker()
    private lazy var touchBarController = TouchBarController(config: config, usageTracker: usageTracker)

    private var socketServer: HookSocketServer?
    private var statusItem: NSStatusItem?
    private var sessions = Sessions()
    private var pruneTimer: Timer?

    // Everyday
    private let watcher = SystemWatcher()
    private var conditions = Conditions()
    private var everydayTimer: Timer?
    private var titleTimer: Timer?
    private var browserTitle: String?
    /// The page in front (Chromium browsers) and its cached favicon, for the automatic pack.
    private var siteHost: String?
    private var siteLogo: NSImage?
    private var siteLogos: [String: NSImage] = [:]   // per host; one Chrome profile visits few hundred sites at most
    private var lastTerminal: NSRunningApplication?
    /// The last app Claude was used in (a terminal or the Claude desktop app): where "Go to Claude" goes.
    private var lastClaudeApp: NSRunningApplication?
    static let claudeDesktop = "com.anthropic.claudefordesktop"
    private let notifier = Notifier()
    private var claudeDoneAwayAt: Date?
    private var seenDoneAt: Date?
    /// The "Finished" bar closes by itself: after 8 s, on any key, or when you switch apps.
    static let finishedShowFor: TimeInterval = 8
    private var finishedShowing = false
    private var finishedDismissed: Date?      // the doneAt whose Finished bar you've moved past
    private var ignoredPrompt: String?        // the waiting prompt you tapped Ignore on (session + prompt)
    /// Which waiting prompt this is: the session and its question, so Ignore lasts until Claude asks again.
    static func promptKey(_ session: String, _ permission: String?) -> String { session + "\u{1}" + (permission ?? "") }
    private var keyMonitor: Any?
    static var lastKeyAt = Date.distantPast
    /// Messengers (config "messengers"): Dock badges going up bring a character with the news.
    private let dockBadges = DockBadges()
    private let meetings = Meetings()
    private let weatherFeed = WeatherFeed()
    private var homeOpen = false
    /// You asked to see Claude over the current app's own bar (reset on app switch).
    private var claudeOverApp = false
    private var planLimits = PlanLimits()
    private let usageAPI = UsageAPI()
    /// Live usage on? Starts from config; the setup window can turn it on without a restart.
    private lazy var liveOn = config.liveUsage
    /// Our own config write (from the setup window) shouldn't restart the app.
    private var ignoreConfigChangesUntil = Date.distantPast
    private var signedInCache: (ok: Bool, at: Date)?
    private lazy var setupWindow = UsageSetupWindow(hooks: .init(
        isOn: { [weak self] in self?.liveOn ?? false },
        turnOn: { [weak self] in self?.turnOnLiveUsage() },
        signedIn: { [weak self] done in self?.checkSignedIn(done) },
        openLogin: { [weak self] in self?.openClaudeLogin() },
        checkNow: { [weak self] in self?.fetchLiveLimits(force: true) },
        limits: { [weak self] in self?.planLimits ?? PlanLimits() },
        lastProblem: { [weak self] in self?.usageHint }))
    /// Why live limits aren't coming, in plain words (nil when fine).
    private var usageHint: String?

    // Control Strip
    private static let stripID = NSTouchBarItem.Identifier("dev.crewbar.strip")
    /// Sonu, the pet in the Control Strip (usage, time left, battery; moods from Claude and the Mac).
    private let stripClawd = SonuView(frame: NSRect(x: 0, y: 0, width: 88, height: 30))
    private var stripActive = false
    private var stripItem: NSCustomTouchBarItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        FloatingStrip.setUp(config.strip)
        ClawdView.minimal = config.minimal
        watchKeysForFinished()
        if config.messengers {
            dockBadges.onRise = { [weak self] r in
                guard r.bundleID != self?.frontBundleID else { return }    // you're already in that app
                self?.touchBarController.messenger.deliver(.init(bundleID: r.bundleID, name: r.name, added: r.added, dot: r.dot))
            }
            dockBadges.start()
        }
        if config.messengers || config.meetings {
            touchBarController.messenger.onOpen = { n in
                if let link = n.link { NSWorkspace.shared.open(link); return }
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: n.bundleID) {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        }
        if config.meetings {
            meetings.onSoon = { [weak self] n in self?.touchBarController.messenger.deliver(n) }
            meetings.start()
        }
        if config.weather {
            weatherFeed.onUpdate = { [weak self] w in self?.stripClawd.weather = w }
            weatherFeed.start()
        }
        // For recording demos: CREWBAR_MESSENGER_DEMO=1 brings a WhatsApp messenger every 20 s.
        if ProcessInfo.processInfo.environment["CREWBAR_MESSENGER_DEMO"] != nil {
            Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
                self?.touchBarController.messenger.deliver(.init(bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp", added: 2, dot: false))
            }
        }
        setUpMenuBarItem()
        // For recording demos: CREWBAR_TANTRUM_DEMO=1 plays every tantrum in turn, one every 6.5 s.
        if ProcessInfo.processInfo.environment["CREWBAR_TANTRUM_DEMO"] != nil {
            let moods: [ClawdView.Mood] = [.thinking, .focus, .hot, .watching, .spreadsheet, .chatting, .mailing, .building, .posing, .wearing]
            var i = 0
            Timer.scheduledTimer(withTimeInterval: 6.5, repeats: true) { [weak self] _ in
                self?.touchBarController.clawd.onTantrum?(moods[i % moods.count]); i += 1
            }
        }
        log.info("launch: accessibility trusted = \(KeySender.ensureTrusted())")

        try? FileManager.default.createDirectory(at: Config.directory, withIntermediateDirectories: true)
        let server = HookSocketServer(path: Config.socketPath) { [weak self] data in
            DispatchQueue.main.async { self?.handleHookPayload(data) }
        }
        do {
            try server.start()
            socketServer = server
        } catch {
            NSLog("CrewBar: could not open hook socket — \(error.localizedDescription)")
        }

        touchBarController.onAnswered = { [weak self] in
            guard let self = self, let shown = self.sessions.shown else { return }
            self.sessions.answered(shown.id)
            self.refresh()
        }
        touchBarController.onOpenTerminal = { [weak self] in self?.openTerminal() }
        touchBarController.onIgnorePrompt = { [weak self] in
            guard let self = self, let shown = self.sessions.shown else { return }
            if shown.session.permission != nil {
                self.ignoredPrompt = Self.promptKey(shown.id, shown.session.permission)
            } else {   // Close on "Finished ✓": that finish is seen
                self.finishedDismissed = shown.session.doneAt
                self.finishedShowing = false
            }
            self.refresh()
        }
        touchBarController.onToggleFocus = { [weak self] in self?.toggleFocus() }
        touchBarController.onGetLimits = { [weak self] in self?.setupWindow.show() }
        touchBarController.onUsageOpened = { [weak self] in self?.fetchLiveLimits(force: true) }
        touchBarController.onShowClaude = { [weak self] in self?.claudeOverApp = true; self?.refresh() }
        touchBarController.onBackToApp = { [weak self] in self?.claudeOverApp = false; self?.refresh() }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontmostAppChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)

        setUpControlStrip()
        if CommandLine.arguments.contains("--setup") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.setupWindow.show() }
        }
        planLimits = Self.loadLimits()
        if config.notify {
            notifier.onClick = { [weak self] in self?.openTerminal() }
            notifier.start()
        }
        watchConfig()

        // Sessions that crash never send SessionEnd; sweep them out. The same
        // tick lets Clawd fall asleep and start sweating on long turns.
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.sessions.prune(olderThan: self.config.staleMinutes)
            self.refresh()
        }
        // Battery, CPU, mic and time change slowly; a few seconds is plenty.
        everydayTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.sampleEveryday()
        }
        sampleEveryday()
        fetchLiveLimits(force: true)   // fresh numbers right after a start, not up to 5 min later
        frontmostAppChanged(nil)
    }

    // MARK: - Hook events

    private func handleHookPayload(_ data: Data) {
        // Status-line payloads (no hook_event_name) carry the plan's usage limits.
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], json["hook_event_name"] == nil {
            if var limits = PlanLimits.parse(json) {
                limits.updatedAt = Date()
                planLimits = limits
                Self.saveLimits(json["rate_limits"], at: limits.updatedAt!)
                log.info("limits 5h \(limits.fiveHour?.used ?? -1) week \(limits.weekly?.used ?? -1)")
                refresh()
            }
            return
        }
        guard let event = try? JSONDecoder().decode(HookEvent.self, from: data) else {
            log.info("undecodable hook payload (\(data.count) bytes)")
            return
        }
        log.info("hook \(event.hookEventName, privacy: .public) session \(event.sessionId ?? "-", privacy: .public) tool \(event.toolName ?? "-", privacy: .public)")
        let before = event.sessionId.flatMap { sessions.all[$0] }
        sessions.apply(event)
        notify(about: event, before: before)
        refresh()
        // The finish flag only stays up briefly; redraw once it's time to settle.
        if event.hookEventName == "Stop" {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.finishedShowFor + 0.1) { [weak self] in self?.refresh() }
            DispatchQueue.main.asyncAfter(deadline: .now() + Everyday.doneFor + 0.1) { [weak self] in self?.refresh() }
        }
    }

    // MARK: - Frontmost app

    private var frontBundleID: String { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }
    private var terminalInFront: Bool { config.terminalBundleIDs.contains(frontBundleID) }

    @objc private func frontmostAppChanged(_ note: Notification?) {
        dismissFinished()
        dockBadges.seen(frontBundleID)             // its badge is seen: only news after this counts
        touchBarController.appSwitched()
        homeOpen = false
        claudeOverApp = false
        browserTitle = nil
        touchBarController.pageTitle = nil
        siteHost = nil; siteLogo = nil
        titleTimer?.invalidate(); titleTimer = nil
        if terminalInFront { lastTerminal = NSWorkspace.shared.frontmostApplication }
        if terminalInFront || frontBundleID == Self.claudeDesktop { lastClaudeApp = NSWorkspace.shared.frontmostApplication }
        // Browsers: the page title tells us Netflix vs YouTube vs Instagram vs anything else.
        if AppPack.browsers.contains(frontBundleID),
           !config.enabledPacks.isDisjoint(with: [.video, .instagram, .sheets, .gmail, .auto]) {
            browserTitle = Self.focusedWindowTitle()
            touchBarController.pageTitle = browserTitle
            lookUpSite()
            titleTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                let t = Self.focusedWindowTitle()
                if t != self.browserTitle { self.browserTitle = t; self.lookUpSite(); self.refresh() }
            }
        }
        refresh()
    }

    /// Reads the front browser page's host and its cached favicon, off the main thread.
    private func lookUpSite() {
        guard !config.enabledPacks.isDisjoint(with: [.auto, .gmail]), let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier, AppPack.browsers.contains(id) else { return }
        let pid = app.processIdentifier
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let host = Logo.browserHost(pid: pid)
            DispatchQueue.main.async {
                guard let self = self, self.frontBundleID == id, host != self.siteHost else { return }
                self.siteHost = host
                // Each site's logo is read from the browser's file once, then kept (a few KB each).
                guard let host = host, self.config.enabledPacks.contains(.auto) else { self.siteLogo = nil; self.refresh(); return }
                if let hit = self.siteLogos[host] { self.siteLogo = hit; self.refresh(); return }
                DispatchQueue.global(qos: .utility).async {
                    let img = Logo.favicon(bundleID: id, host: host)
                    DispatchQueue.main.async {
                        if let img = img { self.siteLogos[host] = img }
                        guard self.siteHost == host else { return }
                        self.siteLogo = img; self.refresh()
                    }
                }
            }
        }
    }

    /// Any other app gets Mimi with its own logo (a site's favicon in Chromium browsers).
    /// Not in Terminal, the Claude app, CrewBar itself, or on the desktop (the town lives there).
    private func autoPack(inTerminal: Bool) -> AppPack? {
        guard config.enabledPacks.contains(.auto), !inTerminal, let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular,   // Dock apps only: not the login window or system prompts
              let id = app.bundleIdentifier, id != Self.claudeDesktop, id != Bundle.main.bundleIdentifier,
              !Self.onDesktop() else { return nil }
        if AppPack.browsers.contains(id) {
            return .auto(name: siteHost.map(Logo.siteName) ?? app.localizedName ?? "Browser", browser: true,
                         logo: siteLogo ?? app.icon)
        }
        return .auto(name: app.localizedName ?? "App", browser: false, logo: app.icon)
    }

    /// Finder is in front with none of its windows open: you're looking at the desktop.
    /// Window owner and layer need no extra permission (only titles would).
    static func onDesktop() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == "com.apple.finder",
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        return !list.contains { w in
            (w[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier
                && (w[kCGWindowLayer as String] as? Int) == 0
                && ((w[kCGWindowBounds as String] as? [String: CGFloat])?["Height"] ?? 0) > 60
        }
    }

    /// Title of the frontmost app's focused window, via Accessibility.
    private static func focusedWindowTitle() -> String? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let w = window else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(w as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success else { return nil }
        return title as? String
    }

    /// Back to where Claude is: the last terminal or Claude app you used.
    private func openTerminal() {
        let app = lastClaudeApp ?? lastTerminal ?? (config.terminalBundleIDs + [Self.claudeDesktop]).lazy
            .compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }.first
        // macOS 14+ refuses activate() from a background app like us; opening the app brings it forward.
        guard let app = app else { return }
        if let url = app.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
        } else { app.activate(options: .activateIgnoringOtherApps) }
    }

    // MARK: - Everyday

    /// Live limits (opt-in): only when the saved numbers are over 5 minutes old,
    /// or right away when you open Usage. UsageAPI keeps its own pace and backoff.
    private func fetchLiveLimits(force: Bool = false) {
        guard liveOn else { return }
        if !force, let at = planLimits.updatedAt, Date().timeIntervalSince(at) < UsageAPI.minInterval { return }
        usageAPI.refresh(force: force) { [weak self] outcome in
            guard let self = self else { return }
            switch outcome {
            case .limits(var l):
                l.updatedAt = Date()
                self.planLimits = l
                Self.saveLimits(l.rateLimitsJSON, at: l.updatedAt!)
                self.usageHint = nil
                log.info("live limits 5h \(l.fiveHour?.used ?? -1) week \(l.weekly?.used ?? -1)")
            case .notSignedIn: self.usageHint = "sign in to Claude Code once: run claude in Terminal"
            case .expired: self.usageHint = "open Claude Code once to refresh its login"
            case .denied: self.usageHint = "CrewBar wasn't allowed to read the login · Set up to try again"
            case .rateLimited: log.info("live limits: rate limited, backing off")
            case .failed: log.info("live limits: request failed")
            }
            self.refresh()
        }
    }

    private func sampleEveryday() {
        if config.everyday { watcher.sample(into: &conditions) }
        fetchLiveLimits()
        if let f = conditions.focusEnd, f <= Date() {
            // Focus done: Bao takes a chai break.
            conditions.focusEnd = nil
            conditions.breakEnd = Date().addingTimeInterval(Everyday.breakLength)
            NSSound(named: "Glass")?.play()
        }
        refresh()
    }

    private func toggleFocus() {
        conditions.focusEnd = conditions.focusEnd == nil ? Date().addingTimeInterval(Everyday.focusLength) : nil
        conditions.breakEnd = nil
        refresh()
    }

    /// Menu bar → Copy Touch Bar picture: the bar as it is now, on the clipboard, ready to paste.
    @objc private func copyTouchBarPicture() {
        // Half a second, so the menu is gone and the bar is awake again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-b", "-c"]          // -b: the Touch Bar, -c: to the clipboard
            try? p.run()
        }
    }

    /// Moves past the Finished bar (any key, or an app switch).
    private func dismissFinished() {
        // Only once it's been up 2 s, so a key you were already typing can't hide it unseen.
        guard finishedShowing, let d = sessions.shown?.session.doneAt, Date().timeIntervalSince(d) > 2 else { return }
        finishedDismissed = sessions.shown?.session.doneAt
        finishedShowing = false
        refresh()
    }

    /// Any key you type closes the Finished bar. Key events are only checked, never read or kept.
    private func watchKeysForFinished() {
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
            Self.lastKeyAt = Date()                                 // messengers wait while you type
            guard let self = self, self.finishedShowing else { return }
            DispatchQueue.main.async { self.dismissFinished() }
        }
    }

    // MARK: - Control Strip

    /// The bar already shows Claude's usage: Sonu drops the usage and time-left lines (no repeats).
    private func sonuSkipUsage() {
        stripClawd.lines = stripClawd.lines.filter { !["5h", "left", "to reset"].contains($0.1) }
    }

    /// What Sonu says, in turns, one short value each (the strip is narrow): usage, time left, week.
    /// At most 5 lines in all; battery stays in his mood (drowsy, ⚡), not in the rotation.
    static func sonuLines(_ l: PlanLimits, stale: Bool, now: Date) -> [(String, String, NSColor)] {
        var out: [(String, String, NSColor)] = []
        if let w = l.fiveHour {
            out.append(("\(Int(w.used.rounded()))%", "5h", stale ? NSColor(white: 0.55, alpha: 1) : PlanLimits.color(w.used)))
            let m = max(0, Int(w.resetsAt.timeIntervalSince(now) / 60))
            out.append((m >= 60 ? "\(m / 60)h\(String(format: "%02d", m % 60))" : "\(m)m", w.used >= 100 ? "to reset" : "left", .white))
        }
        if let w = l.weekly { out.append(("\(Int(w.used.rounded()))%", "week", PlanLimits.color(w.used))) }
        return out
    }

    private func setUpControlStrip() {
        guard config.controlStrip else { return }
        stripClawd.onTap = { [weak self] in
            guard let self = self else { return }
            // Claude running and you're in another app: show (or hide) the Claude bar over it.
            if !self.sessions.isEmpty, !self.terminalInFront, self.frontBundleID != Self.claudeDesktop {
                self.claudeOverApp.toggle()
                self.refresh()
                return
            }
            self.homeOpen.toggle()
            if !self.homeOpen { self.touchBarController.dismiss(); self.restoreStrip() }
            self.refresh()
        }
        stripClawd.onLongPress = { [weak self] in self?.toggleFocus() }
        let item = NSCustomTouchBarItem(identifier: Self.stripID)
        item.view = stripClawd
        stripItem = item
        stripActive = SystemModalTouchBar.addToControlStrip(item)
    }

    /// Dismissing a bar presented for the strip item hides that item too
    /// (seen on macOS 26), so put it back.
    private func restoreStrip() {
        guard stripActive, let item = stripItem else { return }
        SystemModalTouchBar.addToControlStrip(item)
    }

    // MARK: - Touch Bar state

    private func refresh() {
        let now = Date()
        let inTerminal = terminalInFront

        // Claude signals for when you're somewhere else.
        conditions.claudeAsking = !inTerminal && sessions.all.contains { id, s in
            (s.permission != nil || s.question != nil || s.mood == .asking)
                && !(s.permission != nil && Self.promptKey(id, s.permission) == ignoredPrompt)
        }
        if let d = sessions.lastDoneAt, d != seenDoneAt {
            seenDoneAt = d
            if !inTerminal { claudeDoneAwayAt = d; conditions.celebrateAt = d }
        }
        let finishedName = sessions.all.values.filter { $0.doneAt == sessions.lastDoneAt }.first.map { Sessions.title(of: $0) }
        let claudeAlert: String? = conditions.claudeAsking ? "Claude needs you"
            : claudeDoneAwayAt.map { now.timeIntervalSince($0) < Everyday.doneFor } == true
                ? "Finished · \(finishedName ?? "Claude")" : nil

        // The Control Strip Clawd shows Claude's work when there is some, else the everyday mood.
        let claudeLook = sessions.shown.map { Sessions.look($0.session, now: now, sleepAfterMinutes: config.sleepMinutes) }
        let busy: Set<ClawdView.Mood> = [.thinking, .researching, .editing, .running, .skills, .agents, .compacting]
        let claudeBusy = claudeLook.flatMap { busy.contains($0.mood) ? $0.mood : nil }
        stripClawd.mood = Everyday.mood(base: claudeBusy, conditions, now: now)
        let liveNow = planLimits.current(at: now)
        stripClawd.usage = liveNow.fiveHour?.used
        stripClawd.lines = Self.sonuLines(liveNow, stale: liveNow.isStale(at: now), now: now)

        let limits = planLimits.current(at: now)

        // 1. The Claude bar: in the terminal, or anywhere while Claude works, asks, or just finished.
        let s0 = sessions.shown?.session
        let justDone = s0?.doneAt.map { now.timeIntervalSince($0) < Everyday.doneFor } == true
        let active = s0.map { s in
            TouchBarController.busyMoods.contains(claudeLook?.mood ?? .idle) || s.permission != nil
                || s.question != nil || s.work.running != nil || justDone
        } ?? false
        if s0?.permission == nil { ignoredPrompt = nil }   // answered: a later prompt, even the same one, shows again
        // A prompt you ignored stops taking over other apps' bars (the terminal still shows it).
        let ignored = sessions.shown.map { Self.promptKey($0.id, $0.session.permission) == ignoredPrompt && $0.session.permission != nil } ?? false
        let needsAnswer = !ignored && (s0.map { $0.permission != nil || $0.question != nil } ?? false)
        let finishedFresh = s0?.doneAt.map { now.timeIntervalSince($0) < Self.finishedShowFor && $0 != finishedDismissed } == true
        let finishedAway = finishedFresh && !inTerminal   // full bar, so the whole session name fits
        finishedShowing = finishedAway
        let packHere = AppPack.match(bundleID: frontBundleID, title: browserTitle, host: siteHost, enabled: config.enabledPacks) ?? autoPack(inTerminal: inTerminal)
        // The full Claude bar: in Terminal and the Claude app (idle too); anywhere when
        // Claude needs you or just finished; or when you asked for it (tap the strip Clawd).
        // Otherwise other apps keep their own Touch Bar, and the strip Clawd shows Claude.
        let inClaudeDesktop = frontBundleID == Self.claudeDesktop
        // The Claude app's own Touch Bar is only an emoji button: keep Claude's bar there, idle or not.
        let fullClaudeBar = inTerminal || inClaudeDesktop
            || (config.claudeEverywhere && active && (needsAnswer || finishedAway))
            || (claudeOverApp && sessions.shown != nil)
        if let shown = sessions.shown, var look = claudeLook, fullClaudeBar {
            // Near the 5-hour limit Clawd sweats; at the limit it naps until the reset.
            if let five = limits.fiveHour?.used {
                if five >= 100 { look = .init(mood: .sleeping, hard: false) } else if five >= 90 { look.hard = true }
            }
            homeOpen = false
            if let path = shown.session.transcriptPath { usageTracker.watch(transcriptPath: path) }
            let s = shown.session
            log.info("claude bar: \(shown.id, privacy: .public) mood \(look.mood.rawValue, privacy: .public) asking \(s.permission != nil)")
            // Outside the terminal, keys can't answer prompts, so the bar offers "Go to Claude" instead.
            let took = s.work.steps.first.map { Notifier.duration((s.doneAt ?? now).timeIntervalSince($0.at)) }
            let note = !inTerminal && justDone && s.doneAt != finishedDismissed && s.permission == nil && s.question == nil
                ? "Finished ✓" + (took.map { " · took \($0)" } ?? "") : nil
            sonuSkipUsage()   // Claude's bar has the 5h meter and reset time
            touchBarController.show(.claude(.init(look: look, tool: s.tool, turnStart: s.turnStart,
                                                  permission: s.permission, limits: limits, work: s.work,
                                                  question: s.question, inClaudeApp: inTerminal, note: note,
                                                  backTo: claudeOverApp && !inTerminal
                                                      ? (packHere?.name ?? NSWorkspace.shared.frontmostApplication?.localizedName) : nil,
                                                  sessionName: Sessions.title(of: s, now: now))),
                                    trayItem: nil)
            restoreStrip()
            return
        }
        if sessions.isEmpty { usageTracker.stop() }

        // 2. An app pack, the home bar, or a Claude alert when there's no Control Strip to show it.
        let pack = packHere
        log.debug("front \(self.frontBundleID, privacy: .public) pack \(pack?.name ?? "-", privacy: .public)")
        let alertNeedsBar = claudeAlert != nil && !stripActive
        // The desktop (Finder in front, no Finder window): the cast lives on the bar.
        if pack == nil, !homeOpen, !alertNeedsBar, config.everyday, !config.minimal, Self.onDesktop() {
            touchBarController.show(.town(busy: claudeBusy != nil))
            restoreStrip()
            return
        }
        guard pack != nil || homeOpen || alertNeedsBar else {
            if touchBarController.isShowing { touchBarController.dismiss() }
            restoreStrip()   // an app switch may have tucked it away; keep usage in view
            return
        }
        let state = TouchBarController.EverydayState(
            pack: pack,
            mood: Everyday.mood(base: pack?.mood, conditions, now: now),
            focusLeft: Everyday.focusLeft(conditions, now: now),
            status: homeStatus(now: now),
            claudeAlert: claudeAlert,
            focusRunning: conditions.focusEnd != nil,
            hasSession: !sessions.isEmpty,
            limits: limits,
            // Claude still working while you're in this app: Clawd (powered up) takes the character slot.
            claude: config.claudeEverywhere && active && pack != nil ? claudeLook : nil,
            claudeName: s0.map { Sessions.title(of: $0, now: now) },
            battery: conditions.battery)
        // Claude's chip on the bar carries the usage %: the strip Clawd drops its own, so it shows once.
        // Claude's chip on the bar shows the usage: Sonu skips it, so it shows once.
        // Claude's chip or the home bar already shows the usage: Sonu doesn't repeat it.
        if state.claude != nil || state.pack == nil { sonuSkipUsage() }
        touchBarController.show(.everyday(state))
        restoreStrip()
    }

    private func homeStatus(now: Date) -> String {
        var parts: [String] = []
        // Plan limits are the meters; if none are known yet, say where they come from.
        let lim = planLimits.current(at: now)
        if lim.isEmpty {
            parts.append(usageHint ?? (liveOn ? "Plan limits: checking…" : "Plan limits not set up · tap Usage"))
        } else if let at = lim.updatedAt {
            parts.append(PlanLimits.ageText(at, now: now))
        }
        if let f = conditions.focusEnd {
            let m = Int(ceil(f.timeIntervalSince(now) / 60))
            parts.append("focus \(m)m")
        }
        if let b = conditions.breakEnd, b > now { parts.append("break \(Int(ceil(b.timeIntervalSince(now) / 60)))m") }
        if conditions.micLive { parts.append("mic on") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Notifications

    /// Notifies about finished tasks and anything Claude needs, unless you're
    /// already looking at Claude (a terminal or the Claude app in front).
    private func notify(about e: HookEvent, before: Sessions.Session?) {
        guard config.notify, let id = e.sessionId else { return }
        let looking = terminalInFront   // Claude's own notifications are off, so the Claude app gets ours too
        let folder = (sessions.all[id] ?? before).map { Sessions.title(of: $0) } ?? "Claude"
        switch e.hookEventName {
        case "Stop":
            guard !looking, let start = before?.turnStart else { return }
            let took = Date().timeIntervalSince(start)
            guard took >= config.notifyAfterSeconds else { return }
            notifier.post(title: "Task complete ✓", body: "\(folder)\nTook \(Notifier.duration(took))", key: "done-\(id)")
        case "Notification":
            guard !looking, let msg = e.message else { return }
            if e.isPermissionRequest {
                notifier.post(title: "Claude needs your permission", body: "\(folder)\n\(TouchBarController.shortPrompt(msg))",
                              key: "ask-\(id)")
            } else {
                notifier.post(title: "Claude is waiting for you", body: "\(folder)\n\(msg)", key: "wait-\(id)")
            }
        case "PreToolUse" where e.toolName == "AskUserQuestion":
            guard !looking, let q = e.toolInput?.questions?.first else { return }
            notifier.post(title: "Claude has a question", body: "\(folder)\n\(q.question)", key: "ask-\(id)")
        default:
            break
        }
    }

    @objc private func openUsageSetup() { setupWindow.show() }
    private let settingsWindow = SettingsWindow()
    @objc private func openSettings() { settingsWindow.show() }

    /// Saves the switch to config.json and applies it at once.
    @objc private func toggleMinimal() {
        let url = Config.directory.appendingPathComponent("config.json")
        var json = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        json["minimal"] = !config.minimal
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]),
              (try? data.write(to: url, options: .atomic)) != nil else { return }
        ignoreConfigChangesUntil = Date().addingTimeInterval(1)   // applied here; skip the watcher's echo
        reloadConfig()
    }

    /// Setup step 1: turn live usage on now and remember it in config.json.
    private func turnOnLiveUsage() {
        liveOn = true
        let url = Config.directory.appendingPathComponent("config.json")
        var json = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        json["liveUsage"] = true
        if let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) {
            ignoreConfigChangesUntil = Date().addingTimeInterval(3)
            try? data.write(to: url, options: .atomic)
        }
        fetchLiveLimits(force: true)
    }

    /// Where `claude` is: on PATH-like places, else the copy inside the Claude app.
    static func claudePath() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let fixed = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
        if let p = fixed.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) { return p }
        let base = "\(home)/Library/Application Support/Claude/claude-code"
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: base))?.sorted {
            $0.compare($1, options: .numeric) == .orderedAscending } ?? []
        for v in versions.reversed() {
            for build in (try? FileManager.default.contentsOfDirectory(atPath: "\(base)/\(v)")) ?? [] {
                let p = "\(base)/\(v)/\(build)/claude.app/Contents/MacOS/claude"
                if FileManager.default.isExecutableFile(atPath: p) { return p }
            }
        }
        return nil
    }

    /// Setup step 2 check: `claude auth status` (no secrets), cached for 10 s.
    private func checkSignedIn(_ done: @escaping (Bool) -> Void) {
        if let c = signedInCache, Date().timeIntervalSince(c.at) < 10 { return done(c.ok) }
        guard let claude = Self.claudePath() else { return done(false) }
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: claude)
            p.arguments = ["auth", "status"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = Pipe()
            var ok = false
            if (try? p.run()) != nil {
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                ok = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["loggedIn"] as? Bool ?? false
            }
            DispatchQueue.main.async { self.signedInCache = (ok, Date()); done(ok) }
        }
    }

    /// Setup step 2 action: a Terminal window running `claude auth login`, with the steps on screen.
    private func openClaudeLogin() {
        guard let claude = Self.claudePath() else {
            NSWorkspace.shared.open(URL(string: "https://docs.claude.com/en/docs/claude-code/setup")!)
            return
        }
        let script = Config.directory.appendingPathComponent("claude-login.command")
        let quoted = "'" + claude.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let body = """
        #!/bin/zsh
        clear
        echo "Sign in to Claude Code for CrewBar's live usage:"
        echo "  1. A browser page opens: click Authorize."
        echo "  2. If it shows a code, copy it, paste it here (Cmd+V) and press Return."
        echo
        \(quoted) auth login
        echo
        echo "Done. You can close this window and go back to CrewBar's setup."
        """
        try? body.write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        signedInCache = nil
        NSWorkspace.shared.open([script], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Saved limits

    private static var limitsURL: URL { Config.directory.appendingPathComponent("limits.json") }

    /// Keeps the last plan limits, so the meters show after a restart too.
    private static func saveLimits(_ raw: Any?, at: Date) {
        guard let raw = raw, let data = try? JSONSerialization.data(withJSONObject: [
            "rate_limits": raw, "received_at": at.timeIntervalSince1970]) else { return }
        try? data.write(to: limitsURL, options: .atomic)
    }

    private static func loadLimits() -> PlanLimits {
        guard let data = try? Data(contentsOf: limitsURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return PlanLimits() }
        var limits = PlanLimits.parse(json) ?? PlanLimits()
        limits.updatedAt = (json["received_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        return limits
    }

    // MARK: - Menu bar

    private func setUpMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarIcon()

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "CrewBar is watching for Claude Code sessions",
                                action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let configItem = NSMenuItem(title: "Open Config Folder",
                                    action: #selector(openConfigFolder), keyEquivalent: "")
        configItem.target = self
        menu.addItem(configItem)
        menu.addItem(.separator())
        let setupItem = NSMenuItem(title: "Set up live usage…", action: #selector(openUsageSetup), keyEquivalent: "")
        setupItem.target = self
        menu.addItem(setupItem)
        let shotItem = NSMenuItem(title: "Copy Touch Bar picture", action: #selector(copyTouchBarPicture), keyEquivalent: "")
        shotItem.target = self
        menu.addItem(shotItem)
        let minimalItem = NSMenuItem(title: "Minimal mode (no animations)", action: #selector(toggleMinimal), keyEquivalent: "")
        minimalItem.target = self
        minimalItem.state = config.minimal ? .on : .off
        menu.addItem(minimalItem)
        self.minimalItem = minimalItem
        let restartItem = NSMenuItem(title: "Restart CrewBar", action: #selector(restartNow), keyEquivalent: "r")
        restartItem.target = self
        menu.addItem(restartItem)
        menu.addItem(NSMenuItem(title: "Quit CrewBar",
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    // MARK: - Restart

    /// Exit code that asks launchd (KeepAlive on unsuccessful exit) to start us again.
    static let restartExitCode: Int32 = 75
    private var configWatch: DispatchSourceFileSystemObject?

    /// Saving config.json applies the new settings on their own (see `reloadConfig`).
    private func watchConfig() {
        configWatch?.cancel()
        let path = Config.directory.appendingPathComponent("config.json").path
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                               eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self = self, Date() > self.ignoreConfigChangesUntil else { return }
            // Editors save in bursts; give the write a moment to finish.
            self.ignoreConfigChangesUntil = Date().addingTimeInterval(0.5)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.reloadConfig() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        configWatch = source
    }

    /// New settings apply in place, no restart. Only those that start or stop a watcher, or move the
    /// bar between the Touch Bar and the strip, still restart CrewBar (about a second).
    private func reloadConfig() {
        let new = Config.load(), old = config
        if new.controlStrip != old.controlStrip || new.messengers != old.messengers || new.meetings != old.meetings
            || new.weather != old.weather || new.strip != old.strip || new.liveUsage != old.liveUsage
            || new.notify != old.notify {
            log.info("config.json changed; restarting for a setting that needs it")
            restartNow()
            return
        }
        log.info("config.json changed; applied live")
        config = new
        ClawdView.minimal = new.minimal
        minimalItem?.state = new.minimal ? .on : .off
        touchBarController.apply(new)
        refresh()
        watchConfig()   // an atomic save replaced the file: watch the new one
    }

    /// Tells the keep-alive script that this was a real Quit, so it stays quit.
    func applicationWillTerminate(_ notification: Notification) {
        FileManager.default.createFile(atPath: Config.directory.appendingPathComponent("quit-requested").path,
                                       contents: nil)
    }

    @objc private func restartNow() {
        // Installed: just exit; the LaunchAgent's keep-alive script reopens us.
        // Run by hand (no agent): start a fresh copy first, then leave.
        let agent = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/dev.crewbar.app.plist").path
        if !FileManager.default.fileExists(atPath: agent) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
            try? p.run()
        }
        exit(Self.restartExitCode)
    }

    /// A tiny pixel Clawd for the menu bar, drawn as a template so it follows
    /// light and dark menu bars. Eyes are cut out.
    static func menuBarIcon() -> NSImage {
        let rows = ["..XXXXXXXXXX..", "..X.XXXXX.XX..", "..X.XXXXX.XX..", "XXXXXXXXXXXXXX",
                    "XXXXXXXXXXXXXX", "..XXXXXXXXXX..", "..XXXXXXXXXX..", "..X.X....X.X..", "..X.X....X.X.."]
        let px: CGFloat = 1.25
        let image = NSImage(size: NSSize(width: 14 * px, height: 9 * px + 2), flipped: true) { _ in
            NSColor.black.setFill()
            for (r, line) in rows.enumerated() { for (c, ch) in line.enumerated() where ch == "X" {
                NSRect(x: CGFloat(c) * px, y: 1 + CGFloat(r) * px, width: px, height: px).fill()
            } }
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func openConfigFolder() {
        NSWorkspace.shared.open(Config.directory)
    }
}
