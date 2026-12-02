import AppKit

/// Plain asserts over `Sessions`, run with `CrewBar --selftest` (or `make test`).
enum SelfTest {
    static func run() {
        func ev(_ name: String, _ id: String, msg: String? = nil, tool: String? = nil) -> HookEvent {
            var o: [String: String] = ["hook_event_name": name, "session_id": id, "transcript_path": "/nonexistent/\(id).jsonl"]
            o["message"] = msg; o["tool_name"] = tool
            return try! JSONDecoder().decode(HookEvent.self, from: JSONSerialization.data(withJSONObject: o))
        }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var s = Sessions()

        s.apply(ev("SessionStart", "A"), at: t0)
        s.apply(ev("UserPromptSubmit", "A"), at: t0)
        s.apply(ev("PreToolUse", "A", tool: "Bash"), at: t0)
        precondition(s.shown?.session.mood == .running && s.shown?.session.tool == "Bash")

        // Each kind of tool gets its own Clawd.
        let pack: [(String, ClawdView.Mood)] = [("Grep", .researching), ("WebFetch", .researching), ("Edit", .editing),
            ("Skill", .skills), ("Agent", .agents), ("AskUserQuestion", .asking), ("mcp__x__y", .editing)]
        for (tool, mood) in pack { precondition(Sessions.mood(forTool: tool) == mood, "\(tool) → \(mood)") }

        // A asks permission, then B finishes a turn: A's prompt must survive.
        s.apply(ev("Notification", "A", msg: "Claude needs your permission to use Bash"), at: t0)
        s.apply(ev("Stop", "B"), at: t0.addingTimeInterval(1))
        precondition(s.shown?.id == "A" && s.shown?.session.permission != nil, "other session cleared the prompt")

        // Answered on the keyboard: PostToolUse clears it.
        s.apply(ev("PostToolUse", "A", tool: "Bash"), at: t0.addingTimeInterval(2))
        precondition(s.all["A"]?.permission == nil && s.all["A"]?.mood == .running)

        // Idle notifications are not permission prompts.
        s.apply(ev("Notification", "A", msg: "Claude is waiting for your input"), at: t0.addingTimeInterval(3))
        precondition(s.all["A"]?.permission == nil)

        // Long turns sweat; short ones don't.
        let a = s.all["A"]!
        precondition(!Sessions.look(a, now: t0.addingTimeInterval(60)).hard)
        precondition(Sessions.look(a, now: t0.addingTimeInterval(200)).hard)

        s.apply(ev("PreCompact", "A"), at: t0.addingTimeInterval(4))
        precondition(s.all["A"]?.mood == .compacting)

        s.apply(ev("Stop", "A"), at: t0.addingTimeInterval(4))
        let done = s.all["A"]!
        precondition(done.mood == .done)
        precondition(Sessions.look(done, now: t0.addingTimeInterval(6)).mood == .done)
        precondition(Sessions.look(done, now: t0.addingTimeInterval(10)).mood == .idle)
        precondition(Sessions.look(done, now: t0.addingTimeInterval(4 + 6 * 60)).mood == .sleeping)

        // Skills in config: plain strings and objects both work.
        let cfg = try! JSONDecoder().decode(Config.self, from: Data(##"{"skills":["/init",{"send":"/code-review","title":"Review","icon":"eye","color":"#7fc8f0"}]}"##.utf8))
        precondition(cfg.skills == [Config.Skill(title: "/init", send: "/init"),
                                    Config.Skill(title: "Review", send: "/code-review", icon: "eye", color: "#7fc8f0")])
        precondition(NSColor(hex: "#7fc8f0") != nil && NSColor(hex: "nope") == nil)

        // A crashed session (no SessionEnd) is swept after the stale window.
        s.prune(olderThan: 30, now: t0.addingTimeInterval(31 * 60), modified: { _ in nil })
        precondition(s.isEmpty && s.shown == nil, "stale sessions not pruned")

        s.apply(ev("SessionStart", "C"), at: t0)
        s.apply(ev("SessionEnd", "C"), at: t0)
        precondition(s.isEmpty)
        // App packs: the right one for each app / page title.
        precondition(AppPack.match(bundleID: "com.microsoft.Excel", title: nil)?.kind == .excel)
        precondition(AppPack.match(bundleID: "com.microsoft.Outlook", title: nil)?.kind == .outlook)
        precondition(AppPack.match(bundleID: "net.whatsapp.WhatsApp", title: nil)?.kind == .whatsapp)
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Stranger Things | Netflix")?.name == "Netflix")
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Prime Video: The Boys")?.name == "Prime Video")
        precondition(AppPack.match(bundleID: "com.apple.Safari", title: "lofi beats - YouTube")?.name == "YouTube")
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Search results - Google Search") == nil, "plain pages get no pack")
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Inbox (3) - me@x.com - Gmail")?.kind == .gmail)
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Netflix receipt - me@x.com - Gmail")?.kind == .gmail, "Gmail beats words in the subject")
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Inbox (2) - me@x.com - Acme Mail - Google Chrome", host: "mail.google.com")?.kind == .gmail, "work Gmail")
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Budget - Google Sheets - Google Chrome")?.kind == .sheets, "browser name in the title")
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Inbox - me@x.com - Gmail - Google Chrome (Incognito)")?.kind == .gmail)
        precondition(Logo.host(of: "docs.google.com/spreadsheets/d/1") == "docs.google.com" && Logo.host(of: "how to cook rice") == nil)
        precondition(Logo.siteName("www.notion.so") == "Notion")
        let dot = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { r in
            NSColor.systemRed.setFill(); r.fill(); NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 6, height: 6).fill(); return true }
        let px = Logo.pixelate(dot)!
        precondition(px.cells.count == Logo.size && px.body.redComponent > 0.8 && px.body.greenComponent < 0.5, "logo's main color")
        precondition(AppPack.match(bundleID: "org.videolan.vlc", title: nil)?.kind == .video)
        precondition(AppPack.match(bundleID: "com.microsoft.Excel", title: nil, enabled: [.video]) == nil, "disabled pack")
        precondition(AppPack.match(bundleID: "com.microsoft.teams2", title: nil)?.kind == .teams)
        precondition(AppPack.match(bundleID: "com.apple.systempreferences", title: nil)?.kind == .settings)
        precondition(AppPack.match(bundleID: "com.google.Chrome", title: "Instagram")?.kind == .instagram)
        precondition(AppPack.settings.buttons.contains { if case .open(let u) = $0.action { return URL(string: u) != nil }; return false })
        let netflix = AppPack.match(bundleID: "com.google.Chrome", title: "Netflix")!
        precondition(netflix.buttons.contains { $0.action == .keys("s") }, "Netflix has skip intro")
        let yt = AppPack.match(bundleID: "com.google.Chrome", title: "YouTube")!
        precondition(yt.buttons.first?.action == .seek(back: "j", fwd: "l", secs: 10), "YouTube seeks 10 s with j / l on the dial")

        // Meetings: heads-up at 10 and 1 min; the join link is found in notes.
        let m0 = Date()
        precondition(Meetings.stage(start: m0.addingTimeInterval(300), now: m0) == 10 && Meetings.stage(start: m0.addingTimeInterval(30), now: m0) == 1)
        precondition(Meetings.stage(start: m0.addingTimeInterval(900), now: m0) == nil && Meetings.stage(start: m0.addingTimeInterval(-120), now: m0) == nil)
        precondition(Meetings.link(url: nil, text: "Join: <https://teams.microsoft.com/l/meetup-join/abc> ok")?.host == "teams.microsoft.com")
        precondition(Meetings.link(url: nil, text: "Room 4") == nil)
        precondition(Meetings.link(url: URL(string: "https://evilzoom.us/x"), text: "") == nil && Meetings.link(url: URL(string: "file:///etc/x"), text: "") == nil)
        precondition(Meetings.link(url: nil, text: "https://us02web.zoom.us/j/1")?.host == "us02web.zoom.us")
        precondition(AppPack.excel.page2?.count == 13 && AppPack.excel.buttons.first?.action == .flip)
        precondition(SeekDial.clock(760) == "12:40" && SeekDial.clock(3725) == "1:02:05" && SeekDial.clock(-3) == "0:00")
        precondition(VideoBridge.supports("com.google.Chrome") && VideoBridge.supports("com.apple.QuickTimePlayerX") && !VideoBridge.supports("org.videolan.vlc"))
        precondition(SeekDial.showName(nowPlaying: "Netflix", page: "Stranger Things | Netflix - Google Chrome") == "Stranger Things")
        precondition(SeekDial.showName(nowPlaying: "Lofi beats", page: "x") == "Lofi beats")
        precondition(SeekDial.showName(nowPlaying: "", page: "(3) Big Talk - YouTube - Google Chrome") == "Big Talk")
        precondition(SeekDial.showName(nowPlaying: "Netflix", page: "Netflix") == nil, "only the site's name: show the time left instead")
        let sonuL = AppDelegate.sonuLines(PlanLimits(fiveHour: .init(used: 71, resetsAt: Date().addingTimeInterval(3700)), weekly: .init(used: 40, resetsAt: Date()), updatedAt: Date()),
                                       stale: false, now: Date())
        precondition(sonuL.map { $0.1 } == ["5h", "left", "week"] && sonuL.first?.0 == "71%", "Sonu's lines: usage, time left, week (no battery)")
        // Sonu's taps: one, a double, three quick ones (anger); a slow tap starts a new burst.
        precondition(SonuView.tapCount([5]) == 1 && SonuView.tapCount([5, 5.2]) == 2 && SonuView.tapCount([5, 5.2, 5.5]) == 3, "tap bursts")
        precondition(SonuView.tapCount([5, 5.7]) == 1 && SonuView.tapCount([5, 5.2, 5.9, 6.1]) == 2 && SonuView.tapCount([4, 4.35, 4.7, 5.05, 5.4]) == 4, "tap gaps and the 1.2 s window")
        // Weather codes and open-meteo's reply → Sonu's outfit.
        precondition(WeatherNow.isSnow(code: 71) && WeatherNow.isSnow(code: 86) && !WeatherNow.isSnow(code: 61) && !WeatherNow.isSnow(code: 0))
        precondition(WeatherNow.isRain(code: 51) && WeatherNow.isRain(code: 67) && WeatherNow.isRain(code: 82) && !WeatherNow.isRain(code: 3) && !WeatherNow.isRain(code: 95))
        let wx = WeatherNow.parse(Data(#"{"current":{"temperature_2m":4.2,"wind_speed_10m":31,"precipitation":0.4,"weather_code":73}}"#.utf8))
        precondition(wx == WeatherNow(tempC: 4.2, windKmh: 31, rain: false, snow: true) && wx!.cold && wx!.windy && !wx!.hot, "weather parse")
        precondition(WeatherNow.parse(Data(#"{"current":{"temperature_2m":34,"wind_speed_10m":5,"precipitation":0,"weather_code":61}}"#.utf8)).map { $0.hot && $0.rain && !$0.cold } == true)
        precondition(WeatherNow.parse(Data(#"{"current":{"temperature_2m":"x"}}"#.utf8)) == nil && WeatherNow.parse(Data("junk".utf8)) == nil
                     && WeatherNow.parse(Data(#"{"current":{"temperature_2m":999,"wind_speed_10m":5}}"#.utf8)) == nil, "bad weather JSON")
        // Every built-in shortcut parses; junk doesn't.
        let packs = [AppPack.excel, AppPack.outlook, AppPack.whatsapp, AppPack.teams, AppPack.settings, AppPack.instagram, AppPack.sheets, AppPack.gmail, AppPack.auto(name: "x", browser: true, logo: nil), AppPack.auto(name: "x", browser: false, logo: nil), netflix, yt, AppPack.video(name: "VLC", native: true)]
        for pack in packs { for b in pack.buttons + (pack.page2 ?? []) {
            if case .keys(let k) = b.action { precondition(KeySender.parse(k) != nil, "unparsed shortcut \(k) in \(pack.name)") }
            if case let .seek(bk, fw, _) = b.action { precondition(KeySender.parse(bk) != nil && KeySender.parse(fw) != nil, "unparsed seek key in \(pack.name)") }
        } }
        precondition(KeySender.parse("cmd+shift+t").map { $0.0 == 17 && $0.1.contains(.maskCommand) && $0.1.contains(.maskShift) } == true)
        precondition(KeySender.parse("cmd+nope") == nil && KeySender.parse("a+b") == nil)

        // Everyday mood priority.
        let now = Date()
        var c = Conditions()
        precondition(Everyday.mood(base: .watching, c, now: now) == .watching)
        c.hour = 23
        precondition(Everyday.mood(base: nil, c, now: now) == .night)
        c.breakEnd = now.addingTimeInterval(60)
        precondition(Everyday.mood(base: .spreadsheet, c, now: now) == .focusBreak, "chai break")
        c.focusEnd = now.addingTimeInterval(600)
        precondition(Everyday.mood(base: .spreadsheet, c, now: now) == .focus)
        c.cpu = 0.9
        precondition(Everyday.mood(base: .spreadsheet, c, now: now) == .hot)
        c.battery = 10
        precondition(Everyday.mood(base: nil, c, now: now) == .lowBattery)
        c.onPower = true; c.pluggedInAt = now
        precondition(Everyday.mood(base: nil, c, now: now) == .charging)
        c.micLive = true
        precondition(Everyday.mood(base: .watching, c, now: now) == .meeting)
        precondition(Everyday.mood(base: .calling, c, now: now) == .calling, "Teams keeps Bao on calls")
        c.celebrateAt = now
        precondition(Everyday.mood(base: nil, c, now: now) == .done)
        c.claudeAsking = true
        precondition(Everyday.mood(base: .watching, c, now: now) == .asking, "Claude needing you wins")
        precondition(abs(Everyday.focusLeft(Conditions(focusEnd: now.addingTimeInterval(750)), now: now) - 0.5) < 0.01)

        precondition(TouchBarController.shortPrompt("Claude needs your permission to use Bash") == "Use Bash?")
        precondition(TouchBarController.shortPrompt("Claude needs your permission to use mcp__github__create_issue") == "Use github?")
        precondition(TouchBarController.shortPrompt("Something else") == "Something else")

        // Everyday moods are acted by the cast; Claude's stay Clawd.
        for m: ClawdView.Mood in [.watching, .night, .spreadsheet, .mailing, .chatting, .meeting, .lowBattery, .charging, .hot, .focus, .focusBreak, .calling, .building, .posing, .wearing] {
            precondition(ClawdView.castMoods.contains(m), "\(m) has a character")
        }
        for m: ClawdView.Mood in [.idle, .thinking, .editing, .asking, .done, .sleeping] {
            precondition(!ClawdView.castMoods.contains(m), "\(m) stays Clawd")
        }

        // Token usage: one reply logged as several lines counts once; context = latest reply.
        func line(_ id: String, _ input: Int, _ read: Int, _ out: Int) -> String {
            #"{"type":"assistant","message":{"id":"\#(id)","usage":{"input_tokens":\#(input),"cache_read_input_tokens":\#(read),"cache_creation_input_tokens":0,"output_tokens":\#(out)}}}"#
        }
        var u = UsageTracker.Counts()
        UsageTracker.ingest(Data(([line("m1", 5, 1000, 50), line("m1", 5, 1000, 50), line("m1", 5, 1000, 50),
                        #"{"type":"user","message":{"content":"hi"}}"#, line("m2", 2, 3000, 70)].joined(separator: "\n") + "\n").utf8), into: &u)
        precondition(u.output == 120, "duplicate lines counted once (got \(u.output))")
        precondition(u.context == 3002, "context is the latest reply")
        precondition(UsageTracker.compact(508_754) == "509k" && UsageTracker.compact(1_250_000) == "1.25M")

        // Slap combo: quick taps chain, a pause starts over.
        precondition(ClawdView.nextCombo(0, sinceLast: 99) == 1)
        precondition(ClawdView.nextCombo(4, sinceLast: 0.3) == 5)
        precondition(ClawdView.nextCombo(9, sinceLast: 1.2) == 1)
        // Messengers: Dock badge labels, and who brings what.
        precondition(DockBadges.count("5") == (5, false) && DockBadges.count("•") == (1, true) && DockBadges.count("") == (0, false))
        precondition(DockBadges.count("99+").n == 99)
        precondition(MessengerView.messenger("net.whatsapp.WhatsApp") == .kiki && MessengerView.messenger("com.apple.mail") == .pip)
        precondition(MessengerView.messenger("com.example.unknown") == .mimi)
        // Rage: annoyed at 2 quick taps, angry at 4, a tantrum at 6; every cast mood has its own.
        precondition([1, 2, 3, 4, 5, 6].map { ClawdView.rageLevel(combo: $0) } == [0, 1, 1, 2, 2, 3])
        precondition(TantrumView.kind(for: .focus) == .tsunami && TantrumView.kind(for: .thinking) == .rockets)
        precondition(Set(ClawdView.castMoods.map(TantrumView.kind(for:))).count >= 9, "tantrums for the cast")
        precondition((0..<50).allSatisfy { _ in TantrumView.random(after: .rockets) != .rockets }, "never the same tantrum twice")

        // Plan limits from a status-line payload (documented shape).
        let sl = try! JSONSerialization.jsonObject(with: Data(#"{"model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":30,"resets_at":2000000000},"seven_day":{"used_percentage":62.4,"resets_at":2000300000}}}"#.utf8)) as! [String: Any]
        let lim = PlanLimits.parse(sl)!
        precondition(lim.fiveHour?.used == 30 && lim.weekly?.used == 62.4)
        precondition(PlanLimits.parse(["model": "x"]) == nil, "no rate_limits → nil")
        precondition(lim.current(at: Date(timeIntervalSince1970: 2_000_100_000)).fiveHour == nil, "reset windows drop")
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let reset = Date(timeIntervalSince1970: 1_764_547_200 + 22 * 3600 + 50 * 60)   // 2025-12-01 22:50 UTC (Mon)
        precondition(PlanLimits.resetText(reset, wide: false, now: Date(timeIntervalSince1970: 1_764_547_200 + 3600), calendar: utc) == "10:50p")
        precondition(PlanLimits.resetText(reset, wide: true, now: Date(timeIntervalSince1970: 1_764_547_200 - 86400), calendar: utc) == "Mon 10:50 PM")

        // Work map: same rules as the work-map mod.
        func ti(_ j: String) -> HookEvent.ToolInput { try! JSONDecoder().decode(HookEvent.ToolInput.self, from: Data(j.utf8)) }
        precondition(Station.classify(tool: "Bash", input: ti(#"{"command":"ssh -i k me@1.2.3.4 ls","description":"Check PC"}"#)) == (.remote, "Check PC"))
        precondition(Station.classify(tool: "Bash", input: ti(#"{"command":"git clone x"}"#)).station == .network)
        precondition(Station.classify(tool: "Bash", input: ti(#"{"command":"make test"}"#)) == (.shell, "make"))
        precondition(Station.classify(tool: "Read", input: ti(#"{"file_path":"/a/memory/x.md"}"#)) == (.memory, "Read x.md"))
        precondition(Station.classify(tool: "Edit", input: ti(#"{"file_path":"/a/b.py"}"#)).station == .files)
        precondition(Station.classify(tool: "mcp__Claude_Browser__navigate", input: nil) == (.browser, "navigate"))
        precondition(Station.classify(tool: "mcp__github__create_issue", input: nil).station == .network)
        precondition(Station.classify(tool: "Skill", input: ti(#"{"skill":"toolkit-router"}"#)) == (.skills, "toolkit-router"))
        precondition(Station.classify(tool: "Agent", input: ti(#"{"description":"Review diff","prompt":"x"}"#)) == (.agents, "Review diff"))

        // Hooks build the step log: running → done / failed, with times.
        func hook(_ j: String) -> HookEvent { try! JSONDecoder().decode(HookEvent.self, from: Data(j.utf8)) }
        var w = Sessions()
        w.apply(hook(#"{"hook_event_name":"UserPromptSubmit","session_id":"W"}"#), at: t0)
        w.apply(hook(#"{"hook_event_name":"PreToolUse","session_id":"W","tool_name":"Bash","tool_use_id":"t1","tool_input":{"command":"make test","description":"Run tests"}}"#), at: t0)
        precondition(w.all["W"]?.work.running?.label == "Run tests")
        precondition(w.all["W"]?.work.state(of: .shell, now: t0) == .running)
        w.apply(hook(#"{"hook_event_name":"PostToolUseFailure","session_id":"W","tool_name":"Bash","tool_use_id":"t1"}"#), at: t0.addingTimeInterval(2.5))
        let failedStep = w.all["W"]!.work.steps.last!
        precondition(failedStep.status == .failed && failedStep.seconds == 2.5)
        w.apply(hook(#"{"hook_event_name":"PreToolUse","session_id":"W","tool_name":"Read","tool_use_id":"t2","tool_input":{"file_path":"/x/y.swift"}}"#), at: t0.addingTimeInterval(3))
        w.apply(hook(#"{"hook_event_name":"Stop","session_id":"W"}"#), at: t0.addingTimeInterval(4))
        precondition(w.all["W"]?.work.running == nil, "Stop settles running steps")
        precondition(w.all["W"]?.work.counts[.shell] == 1 && w.all["W"]?.work.counts[.files] == 1)

        // Multiple-choice question: shown while asked, gone once answered.
        w.apply(hook(#"{"hook_event_name":"PreToolUse","session_id":"W","tool_name":"AskUserQuestion","tool_use_id":"q1","tool_input":{"questions":[{"question":"Which name?","header":"Name","multiSelect":false,"options":[{"label":"CrewBar","description":"x"},{"label":"BuddyBar","description":"y"}]}]}}"#), at: t0.addingTimeInterval(5))
        precondition(w.all["W"]?.question?.options.map(\.label) == ["CrewBar", "BuddyBar"])
        precondition(w.anyAsking && w.shown?.id == "W")
        w.apply(hook(#"{"hook_event_name":"PostToolUse","session_id":"W","tool_name":"AskUserQuestion","tool_use_id":"q1"}"#), at: t0.addingTimeInterval(6))
        precondition(w.all["W"]?.question == nil)
        precondition(Notifier.duration(72) == "1m 12s" && Notifier.duration(42) == "42s")

        // Session name: the newest custom title in the transcript, else the folder.
        let tpath = NSTemporaryDirectory() + "crewbar-selftest-\(getpid()).jsonl"
        try! (#"{"type":"custom-title","customTitle":"Old name","sessionId":"x"}"# + "\n"
              + #"{"type":"custom-title","customTitle":"Weekly report review","sessionId":"x"}"# + "\n")
            .write(toFile: tpath, atomically: true, encoding: .utf8)
        var named = Sessions.Session(lastSeen: t0); named.transcriptPath = tpath; named.cwd = "/a/b/crewbar"
        precondition(Sessions.title(of: named) == "Weekly report review")
        // Terminal session: no title, so the start of the first real message.
        let cli = NSTemporaryDirectory() + "crewbar-selftest-cli-\(getpid()).jsonl"
        try! (#"{"type":"user","message":{"role":"user","content":"<command-name>/clear</command-name>"}}"# + "\n"
              + #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"Fix the \"login\" bug in the auth service\nand add a test"}]}}"# + "\n")
            .write(toFile: cli, atomically: true, encoding: .utf8)
        precondition(Sessions.readTitle(cli) == "Fix the \"login\" bug in the auth service", Sessions.readTitle(cli) ?? "nil")
        try? FileManager.default.removeItem(atPath: cli)
        // An agent's first message starts with a hidden note; the real text comes next.
        let agent = NSTemporaryDirectory() + "crewbar-selftest-agent-\(getpid()).jsonl"
        try! (#"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"<system-reminder>x</system-reminder>"},{"type":"text","text":"Review the Touch Bar app"}]}}"# + "\n")
            .write(toFile: agent, atomically: true, encoding: .utf8)
        precondition(Sessions.readTitle(agent) == "Review the Touch Bar app", Sessions.readTitle(agent) ?? "nil")
        try? FileManager.default.removeItem(atPath: agent)
        named.transcriptPath = nil
        precondition(Sessions.title(of: named) == "crewbar")
        try? FileManager.default.removeItem(atPath: tpath)

        // Limit freshness.
        let fresh = PlanLimits(fiveHour: nil, weekly: nil, updatedAt: t0)
        precondition(!fresh.isStale(at: t0.addingTimeInterval(30 * 60)) && fresh.isStale(at: t0.addingTimeInterval(61 * 60)))
        precondition(PlanLimits.ageText(t0, now: t0.addingTimeInterval(20)) == "updated just now")
        precondition(PlanLimits.ageText(t0, now: t0.addingTimeInterval(12 * 60)) == "updated 12m ago")
        precondition(PlanLimits.ageText(t0, now: t0.addingTimeInterval(2 * 3600)) == "updated 2h ago")
        precondition(PlanLimits(fiveHour: nil, weekly: nil).isStale() == false, "unknown is not 'stale'")

        // Live usage response (shape used by the endpoint behind /usage).
        let live = UsageAPI.parse(Data(#"{"five_hour":{"utilization":30.0,"resets_at":"2026-12-01T03:00:00.123Z"},"seven_day":{"utilization":62,"resets_at":"2026-12-03T20:00:00Z"},"seven_day_opus":null}"#.utf8))
        precondition(live?.fiveHour?.used == 30 && live?.weekly?.used == 62, "live usage parse")
        precondition(UsageAPI.parse(Data("{}".utf8)) == nil)
        // Saved in the status-line shape, it reads back the same.
        let round = PlanLimits.parse(["rate_limits": live!.rateLimitsJSON])
        precondition(round?.fiveHour?.used == 30 && round?.weekly?.resetsAt == live?.weekly?.resetsAt)

        // Desktop scene: every home fits the bar and nothing on the ground overlaps.
        let ground = TownView.groundRects()
        for (i, r) in ground.enumerated() {
            precondition(r.minX >= 0 && r.maxX <= TownView.width, "town spot off the bar: \(r)")
            for q in ground[(i + 1)...] where r.intersects(q) { preconditionFailure("town overlap: \(r) \(q)") }
        }
        for w in TownView.Who.allCases { if let p = TownView.perch(w) { precondition(p.y >= 9 * 1.2, "perch too high for a bird") } }

        // Floating strip: a bar's views (minus esc) then the pet, and an old bar's dismiss can't clear a new one.
        final class TwoViews: NSObject, NSTouchBarDelegate {
            func touchBar(_ b: NSTouchBar, makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
                let item = NSCustomTouchBarItem(identifier: id)
                let v = NSView(); v.identifier = NSUserInterfaceItemIdentifier(id.rawValue)
                v.widthAnchor.constraint(equalToConstant: 40).isActive = true
                v.heightAnchor.constraint(equalToConstant: 30).isActive = true
                item.view = v
                return item
            }
        }
        let del = TwoViews()
        func bar(_ ids: [String]) -> NSTouchBar {
            let b = NSTouchBar(); b.delegate = del; b.defaultItemIdentifiers = ids.map { NSTouchBarItem.Identifier($0) }; return b
        }
        let pet = NSView(); pet.widthAnchor.constraint(equalToConstant: 30).isActive = true
        FloatingStrip.setTray(pet)
        let b1 = bar(["dev.crewbar.esc", "a", "b"]), b2 = bar(["c"])
        FloatingStrip.show(b1)
        precondition(FloatingStrip.shownViews.compactMap { $0.identifier?.rawValue } == ["a", "b"] && FloatingStrip.shownViews.last === pet, "strip order")
        FloatingStrip.show(b2)
        FloatingStrip.hide(b1)
        precondition(FloatingStrip.shownViews.count == 2, "old bar's dismiss cleared the new one")
        FloatingStrip.hide(b2)
        precondition(FloatingStrip.shownViews.count == 1 && FloatingStrip.shownViews.first === pet)

        print("selftest: ok")
    }
}
