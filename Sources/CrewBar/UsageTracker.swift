import Foundation

/// Reads the active session's transcript (the JSONL file Claude Code writes,
/// `~/.claude/projects/<project>/<session>.jsonl`) and keeps two numbers:
///
///  - context: how big the conversation is right now — the latest reply's
///    input + cache-read + cache-write tokens (what the model actually saw)
///  - output: tokens Claude has written this session, thinking included
///
/// One reply is logged as several lines (one per text / tool block) that all
/// carry the same usage, so usage is kept per message id, not summed per line.
final class UsageTracker {
    /// What one transcript has given so far; kept per transcript, so switching
    /// between two running sessions resumes instead of rereading megabytes.
    struct Counts {
        var offset: UInt64 = 0
        var context = 0
        var outputByMessage: [String: Int] = [:]
        var output: Int { outputByMessage.values.reduce(0, +) }
    }

    // Read on the main thread only.
    private(set) var contextTokens = 0
    private(set) var outputTokens = 0
    var onUpdate: (() -> Void)?

    private var transcriptURL: URL?
    private var timer: Timer?
    /// Reading and parsing happen off the main thread, so the Touch Bar never stalls.
    private let queue = DispatchQueue(label: "dev.crewbar.usage", qos: .utility)
    private var counts: [URL: Counts] = [:]   // touched on `queue` only

    /// Compact summary for the Touch Bar, e.g. "ctx 509k · out 288k".
    var summary: String {
        "ctx \(Self.compact(contextTokens)) · out \(Self.compact(outputTokens))"
    }

    func watch(transcriptPath: String) {
        let url = URL(fileURLWithPath: transcriptPath)
        guard url != transcriptURL else { return }
        transcriptURL = url
        contextTokens = 0; outputTokens = 0     // this session's numbers arrive with the first read
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        transcriptURL = nil
    }

    private func poll() {
        guard let url = transcriptURL else { return }
        queue.async { [weak self] in
            guard let self = self else { return }
            var c = self.counts[url] ?? Counts()
            guard let handle = try? FileHandle(forReadingFrom: url) else { return }
            defer { try? handle.close() }
            // In 8 MB pieces: transcripts reach hundreds of MB, and one read would hold it all in memory.
            let first = c.offset == 0
            var changed = false
            var more = true
            while more {
                // Each piece is freed before the next one; without the pool they all pile up until the end.
                autoreleasepool {
                    handle.seek(toFileOffset: c.offset)
                    let data = handle.readData(ofLength: Self.chunk)
                    // Only complete lines; a line still being written is read next time.
                    guard let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else {
                        // A full piece with no line end is one giant line (an image or a file dump),
                        // which never carries usage: step over it.
                        if data.count == Self.chunk { c.offset += UInt64(data.count) } else { more = false }
                        return
                    }
                    c.offset += UInt64(lastNewline - data.startIndex + 1)
                    if Self.ingest(data[data.startIndex...lastNewline], into: &c) { changed = true }
                    more = data.count == Self.chunk
                }
            }
            self.counts[url] = c
            guard changed || first else { return }
            let (ctx, out) = (c.context, c.output)
            DispatchQueue.main.async {
                guard self.transcriptURL == url else { return }
                self.contextTokens = ctx
                self.outputTokens = out
                self.onUpdate?()
            }
        }
    }

    static let chunk = 8 << 20
    private static let usageKey = Data("\"usage\"".utf8)

    /// Adds complete JSONL lines; returns whether any usage changed.
    @discardableResult
    static func ingest(_ data: Data, into c: inout Counts) -> Bool {
        var changed = false
        for line in data.split(separator: UInt8(ascii: "\n")) {
            // Most lines (tool results, file dumps) carry no usage: skip them before parsing JSON.
            guard line.range(of: usageKey) != nil,
                  let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  obj["type"] as? String == "assistant",
                  let message = obj["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any] else { continue }
            let id = message["id"] as? String ?? UUID().uuidString
            c.outputByMessage[id] = usage["output_tokens"] as? Int ?? 0
            c.context = (usage["input_tokens"] as? Int ?? 0)
                + (usage["cache_read_input_tokens"] as? Int ?? 0)
                + (usage["cache_creation_input_tokens"] as? Int ?? 0)
            changed = true
        }
        return changed
    }

    static func compact(_ n: Int) -> String {
        switch n {
        case ..<1_000: return "\(n)"
        case ..<1_000_000: return String(format: n < 10_000 ? "%.1fk" : "%.0fk", Double(n) / 1_000)
        default: return String(format: "%.2fM", Double(n) / 1_000_000)
        }
    }
}
