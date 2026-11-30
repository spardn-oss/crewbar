import Foundation

/// Every live Claude Code session and what it's doing, built only from
/// hook events. Each session keeps its own state, so one session finishing
/// a turn never clears another session's permission prompt.
struct Sessions {
    struct Session {
        var transcriptPath: String?
        var mood: ClawdView.Mood = .idle
        var tool: String?
        var turnStart: Date?
        var permission: String?
        var lastSeen: Date
        var doneAt: Date?
        var cwd: String?
        var work = WorkLog()
        /// A multiple-choice question Claude is waiting on (AskUserQuestion).
        var question: HookEvent.ToolInput.Question?
    }

    /// What the bar shows for one session at one moment.
    struct Look: Equatable {
        var mood: ClawdView.Mood
        var hard: Bool
    }

    static let hardAfter: TimeInterval = 180   // a turn this long means "working hard"
    static let doneFor: TimeInterval = 4       // flag stays up this long, then idle

    private(set) var all: [String: Session] = [:]
    /// The session that sent the most recent event.
    private(set) var current: String?

    /// Which Clawd fits each tool.
    static func mood(forTool tool: String?) -> ClawdView.Mood {
        switch tool ?? "" {
        case "Read", "Grep", "Glob", "LS", "LSP", "WebSearch", "WebFetch", "ToolSearch": return .researching
        case "Bash", "BashOutput", "KillShell", "Monitor": return .running
        case "Skill", "SlashCommand": return .skills
        case "Task", "Agent": return .agents
        case "AskUserQuestion", "ExitPlanMode": return .asking
        default: return .editing // Edit, Write, MCP tools, anything new: busy and walking
        }
    }

    mutating func apply(_ e: HookEvent, at now: Date = Date()) {
        guard let id = e.sessionId else { return }
        if e.hookEventName == "SessionEnd" {
            all[id] = nil
            if current == id { current = latest }
            return
        }
        // Events from a session we never saw start (CrewBar launched mid-session) still count.
        var s = all[id] ?? Session(lastSeen: now)
        s.lastSeen = now
        if let t = e.transcriptPath { s.transcriptPath = t }
        if let c = e.cwd { s.cwd = c }

        switch e.hookEventName {
        case "UserPromptSubmit":
            s.mood = .thinking; s.turnStart = now; s.tool = nil; s.permission = nil; s.question = nil
            s.work.add(WorkStep(id: "you-\(now.timeIntervalSince1970)", station: .you, label: "new message",
                                status: .done, at: now))
        case "PreToolUse":
            s.tool = e.toolName; s.mood = Self.mood(forTool: e.toolName)
            if s.turnStart == nil { s.turnStart = now }
            if e.toolName == "AskUserQuestion", let q = e.toolInput?.questions?.first { s.question = q }
            if let tool = e.toolName {
                let c = Station.classify(tool: tool, input: e.toolInput)
                s.work.add(WorkStep(id: e.toolUseId ?? UUID().uuidString, station: c.station, label: c.label,
                                    status: .running, at: now))
            }
        case "PostToolUseFailure":
            s.work.finish(id: e.toolUseId, failed: true, at: now)
            if s.work.running == nil { s.permission = nil; s.question = nil }
        case "PostToolUse":
            s.work.finish(id: e.toolUseId, failed: false, at: now)
            if e.toolName == "AskUserQuestion" { s.question = nil }
            // The tool ran, so its prompt was answered (maybe on the keyboard). With tools
            // running in parallel, another one may still be waiting, so keep that prompt.
            // Keep the activity mood until the next tool, so Clawd doesn't flicker.
            if s.work.running == nil { s.permission = nil }
            if s.mood == .asking {
                // Back to the tool's own mood; a finished question means Claude thinks again.
                let toolMood = Self.mood(forTool: s.tool)
                s.mood = toolMood == .asking ? .thinking : toolMood
            }
        case "Notification":
            if e.isPermissionRequest {
                s.permission = e.message ?? "Claude needs your permission"
                s.mood = .asking
            }
        case "PreCompact":
            s.mood = .compacting
        case "Stop":
            s.mood = .done; s.doneAt = now; s.tool = nil; s.turnStart = nil; s.permission = nil
            s.question = nil
            s.work.settle(at: now)
        default:
            break
        }
        all[id] = s
        current = id
    }

    /// Clears a prompt we just answered from the Touch Bar, without waiting for the next hook.
    mutating func answered(_ id: String) {
        guard var s = all[id] else { return }
        s.permission = nil
        s.question = nil
        if s.mood == .asking { s.mood = Self.mood(forTool: s.tool) }
        all[id] = s
    }

    /// Drops sessions that went quiet (crashed, closed the window) without a SessionEnd.
    mutating func prune(olderThan minutes: Double, now: Date = Date(),
                        modified: (String) -> Date? = Sessions.fileModified) {
        let cutoff = now.addingTimeInterval(-minutes * 60)
        for (id, s) in all {
            let last = max(s.lastSeen, s.transcriptPath.flatMap(modified) ?? .distantPast)
            if last < cutoff { all[id] = nil }
        }
        if let c = current, all[c] == nil { current = latest }
    }

    /// What the bar should show: a session waiting on you wins, else the latest one.
    var shown: (id: String, session: Session)? {
        if let w = all.filter({ $0.value.permission != nil || $0.value.question != nil })
            .max(by: { $0.value.lastSeen < $1.value.lastSeen }) {
            return (w.key, w.value)
        }
        guard let c = current, let s = all[c] else { return nil }
        return (c, s)
    }

    /// The mood to draw now: done fades to idle, long quiet means sleep, long turns mean hard work.
    static func look(_ s: Session, now: Date = Date(), sleepAfterMinutes: Double = 5) -> Look {
        var mood = s.mood
        if mood == .done, let d = s.doneAt, now.timeIntervalSince(d) > doneFor { mood = .idle }
        if mood == .idle, now.timeIntervalSince(s.lastSeen) > sleepAfterMinutes * 60 { mood = .sleeping }
        let busy: Set<ClawdView.Mood> = [.thinking, .researching, .editing, .running, .skills, .agents]
        let hard = busy.contains(mood) && s.turnStart.map { now.timeIntervalSince($0) > hardAfter } == true
        return Look(mood: mood, hard: hard)
    }

    var isEmpty: Bool { all.isEmpty }

    /// The session's full name: the title the Claude app shows (the newest
    /// "custom-title" line), else the start of your first message (terminal
    /// sessions have no title), else the folder it runs in.
    static func title(of s: Session, now: Date = Date()) -> String {
        guard let path = s.transcriptPath else { return folderName(s) }
        if let hit = titleCache[path], now.timeIntervalSince(hit.at) < 30 { return hit.title }
        let t = readTitle(path) ?? folderName(s)
        titleCache[path] = (t, now)
        return t
    }

    /// Transcripts are several MB, so names are read at most every 30 s per session.
    private static var titleCache: [String: (title: String, at: Date)] = [:]

    private static func folderName(_ s: Session) -> String {
        s.cwd.map { ($0 as NSString).lastPathComponent } ?? "Claude"
    }

    static func readTitle(_ path: String) -> String? {
        // Titles are near the end, the first message near the start: read only those parts.
        guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? fh.close() }
        let size = fh.seekToEndOfFile()
        let chunk: UInt64 = 512 * 1024
        fh.seek(toFileOffset: size > chunk ? size - chunk : 0)
        let tail = String(decoding: fh.readDataToEndOfFile(), as: UTF8.self)
        fh.seek(toFileOffset: 0)
        let head = size > chunk ? String(decoding: fh.readData(ofLength: Int(chunk)), as: UTF8.self) : ""
        let lines = (head + "\n" + tail).split(separator: "\n")
        func json(_ l: Substring) -> [String: Any]? {
            try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any]
        }
        // Newest custom title wins (decoded as JSON, so quotes and emoji come out whole).
        for l in lines.reversed() where l.contains("\"custom-title\"") {
            if let t = json(l)?["customTitle"] as? String, !t.isEmpty { return t }
        }
        // Terminal sessions: the start of the first thing you asked.
        for l in lines where l.contains("\"type\":\"user\"") {
            guard let m = json(l)?["message"] as? [String: Any] else { continue }
            // The first readable text: skip hidden notes like <system-reminder>.
            var text = m["content"] as? String
            if text == nil, let parts = m["content"] as? [[String: Any]] {
                text = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                    .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") }
            }
            guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, !t.hasPrefix("<") else { continue }
            let firstLine = t.split(separator: "\n").first.map(String.init) ?? t
            return firstLine.count > 60 ? String(firstLine.prefix(59)) + "…" : firstLine
        }
        return nil
    }

    /// Some session is waiting on you (permission or a question).
    var anyAsking: Bool { all.values.contains { $0.permission != nil || $0.question != nil || $0.mood == .asking } }

    /// When the most recent turn finished, across sessions.
    var lastDoneAt: Date? { all.values.compactMap(\.doneAt).max() }

    private var latest: String? { all.max { $0.value.lastSeen < $1.value.lastSeen }?.key }

    static func fileModified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}
