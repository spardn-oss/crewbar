import Foundation

/// One event forwarded from a Claude Code hook. Claude Code pipes JSON to
/// hook commands on stdin; our hook script relays that JSON to the app's
/// unix socket untouched, so the fields here mirror the official hook input.
/// See: https://docs.anthropic.com/en/docs/claude-code/hooks
struct HookEvent: Decodable {
    let hookEventName: String
    let sessionId: String?
    let transcriptPath: String?
    let cwd: String?
    /// Present on Notification events, e.g.
    /// "Claude needs your permission to use Bash".
    let message: String?
    /// Present on PreToolUse / PostToolUse, e.g. "Bash", "Edit".
    let toolName: String?
    let toolUseId: String?
    /// The few tool arguments the work map needs; everything else is ignored.
    let toolInput: ToolInput?

    struct ToolInput: Decodable {
        var command: String? = nil
        var description: String? = nil
        var filePath: String? = nil
        var path: String? = nil
        var skill: String? = nil
        var query: String? = nil
        /// AskUserQuestion: the multiple-choice questions Claude asks.
        var questions: [Question]? = nil

        struct Question: Decodable, Equatable {
            struct Option: Decodable, Equatable { var label: String }
            var question: String
            var header: String?
            var options: [Option]
            var multiSelect: Bool?
        }

        enum CodingKeys: String, CodingKey {
            case command, description, path, skill, query, questions
            case filePath = "file_path"
        }

        init() {}

        // Tolerant: a field of an unexpected type is just skipped.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            command = try? c.decodeIfPresent(String.self, forKey: .command)
            description = try? c.decodeIfPresent(String.self, forKey: .description)
            filePath = try? c.decodeIfPresent(String.self, forKey: .filePath)
            path = try? c.decodeIfPresent(String.self, forKey: .path)
            skill = try? c.decodeIfPresent(String.self, forKey: .skill)
            query = try? c.decodeIfPresent(String.self, forKey: .query)
            questions = try? c.decodeIfPresent([Question].self, forKey: .questions)
        }
    }

    enum CodingKeys: String, CodingKey {
        case hookEventName = "hook_event_name"
        case sessionId = "session_id"
        case transcriptPath = "transcript_path"
        case cwd
        case message
        case toolName = "tool_name"
        case toolUseId = "tool_use_id"
        case toolInput = "tool_input"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hookEventName = try c.decode(String.self, forKey: .hookEventName)
        sessionId = try c.decodeIfPresent(String.self, forKey: .sessionId)
        transcriptPath = try c.decodeIfPresent(String.self, forKey: .transcriptPath)
        cwd = try c.decodeIfPresent(String.self, forKey: .cwd)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        toolName = try c.decodeIfPresent(String.self, forKey: .toolName)
        toolUseId = try c.decodeIfPresent(String.self, forKey: .toolUseId)
        toolInput = try? c.decodeIfPresent(ToolInput.self, forKey: .toolInput)
    }

    var isPermissionRequest: Bool {
        hookEventName == "Notification" &&
            (message?.localizedCaseInsensitiveContains("permission") ?? false)
    }
}
