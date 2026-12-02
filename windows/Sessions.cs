using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json.Nodes;

namespace CrewBar;

public enum Mood { Idle, Thinking, Researching, Editing, Running, Skills, Agents, Asking, Compacting, Done, Sleeping }

/// Every live Claude Code session, built only from hook events; the same rules as the Mac app's
/// Sessions.swift (one session finishing never clears another session's prompt).
public sealed class Sessions
{
    public sealed class Session
    {
        public Mood Mood = Mood.Idle;
        public string? Tool, Step, Permission, Question, Cwd;
        public List<string> Options = new();
        public DateTime LastSeen;
        public DateTime? TurnStart, DoneAt;
        public int Steps;
        public string Name => string.IsNullOrEmpty(Cwd) ? "Claude" : Path.GetFileName(Cwd.TrimEnd('\\', '/'));
    }

    public readonly Dictionary<string, Session> All = new();
    public string? Current;
    public (double Used, DateTime ResetsAt)? FiveHour, Weekly;

    public static Mood MoodFor(string? tool) => tool switch
    {
        "Read" or "Grep" or "Glob" or "LS" or "LSP" or "WebSearch" or "WebFetch" or "ToolSearch" => Mood.Researching,
        "Bash" or "BashOutput" or "KillShell" or "Monitor" or "PowerShell" => Mood.Running,
        "Skill" or "SlashCommand" => Mood.Skills,
        "Task" or "Agent" => Mood.Agents,
        "AskUserQuestion" or "ExitPlanMode" => Mood.Asking,
        _ => Mood.Editing,
    };

    /// One step in a few words: "Shell · npm test", "Edit · login.ts".
    static string StepText(string tool, JsonNode? input)
    {
        string? S(string k) => input?[k] is JsonValue v && v.TryGetValue(out string? s) ? s : null;
        var detail = S("description") ?? S("command") ?? (S("file_path") is { } f ? Path.GetFileName(f) : null)
                     ?? S("pattern") ?? S("query") ?? S("skill");
        var name = tool == "Bash" || tool == "PowerShell" ? "Shell" : tool.StartsWith("mcp__") ? "Tool" : tool;
        if (detail == null) return name;
        detail = detail.Split('\n')[0];
        return name + " · " + (detail.Length > 40 ? detail[..39] + "…" : detail);
    }

    public void Apply(JsonObject e, DateTime now)
    {
        string? S(string k) => e[k] is JsonValue v && v.TryGetValue(out string? s) ? s : null;
        var id = S("session_id");
        var name = S("hook_event_name");
        if (id == null || name == null) return;
        if (name == "SessionEnd")
        {
            All.Remove(id);
            if (Current == id) Current = Latest;
            return;
        }
        if (!All.TryGetValue(id, out var s)) All[id] = s = new Session();
        s.LastSeen = now;
        if (S("cwd") is { } cwd) s.Cwd = cwd;
        var tool = S("tool_name");
        switch (name)
        {
            case "UserPromptSubmit":
                s.Mood = Mood.Thinking; s.TurnStart = now; s.Tool = null; s.Permission = null; s.Question = null;
                s.Step = "Thinking"; s.Steps = 0;
                break;
            case "PreToolUse":
                s.Tool = tool; s.Mood = MoodFor(tool); s.TurnStart ??= now; s.Steps++;
                if (tool != null) s.Step = StepText(tool, e["tool_input"]);
                if (tool == "AskUserQuestion" && e["tool_input"]?["questions"]?[0] is JsonObject q)
                {
                    s.Question = q["question"]?.GetValue<string>();
                    s.Options = (q["options"] as JsonArray)?.Select(o => o?["label"]?.GetValue<string>() ?? "").ToList() ?? new();
                }
                break;
            case "PostToolUse":
            case "PostToolUseFailure":
                s.Permission = null;
                if (tool == "AskUserQuestion") s.Question = null;
                if (s.Mood == Mood.Asking) s.Mood = MoodFor(s.Tool) == Mood.Asking ? Mood.Thinking : MoodFor(s.Tool);
                break;
            case "Notification":
                var msg = S("message");
                if (msg != null && msg.Contains("permission", StringComparison.OrdinalIgnoreCase))
                {
                    s.Permission = msg; s.Mood = Mood.Asking;
                }
                break;
            case "PreCompact":
                s.Mood = Mood.Compacting;
                break;
            case "Stop":
                s.Mood = Mood.Done; s.DoneAt = now; s.Tool = null; s.Permission = null; s.Question = null;
                s.Step = "Finished";
                break;
        }
        Current = id;
    }

    /// The status line's `rate_limits` (Pro / Max): 5-hour and weekly use.
    public void ApplyStatus(JsonObject j)
    {
        (double, DateTime)? W(string k)
        {
            var w = j["rate_limits"]?[k];
            if (w?["used_percentage"] is not JsonValue u || !u.TryGetValue(out double used)) return null;
            if (w["resets_at"] is not JsonValue r || !r.TryGetValue(out double at)) return null;
            return (used, DateTimeOffset.FromUnixTimeSeconds((long)at).LocalDateTime);
        }
        FiveHour = W("five_hour") ?? FiveHour;
        Weekly = W("seven_day") ?? Weekly;
    }

    public void Answered(string id)
    {
        if (!All.TryGetValue(id, out var s)) return;
        s.Permission = null; s.Question = null;
        if (s.Mood == Mood.Asking) s.Mood = MoodFor(s.Tool);
    }

    public void Prune(double minutes, DateTime now)
    {
        foreach (var id in All.Where(p => now - p.Value.LastSeen > TimeSpan.FromMinutes(minutes)).Select(p => p.Key).ToList())
            All.Remove(id);
        if (Current != null && !All.ContainsKey(Current)) Current = Latest;
    }

    string? Latest => All.OrderByDescending(p => p.Value.LastSeen).Select(p => p.Key).FirstOrDefault();

    /// A session waiting on you wins, else the latest one.
    public (string Id, Session S)? Shown
    {
        get
        {
            var w = All.Where(p => p.Value.Permission != null || p.Value.Question != null)
                       .OrderByDescending(p => p.Value.LastSeen).FirstOrDefault();
            if (w.Value != null) return (w.Key, w.Value);
            return Current != null && All.TryGetValue(Current, out var s) ? (Current, s) : null;
        }
    }

    /// Done fades to idle after 4 s; a long quiet session sleeps.
    public static Mood Look(Session s, DateTime now, double sleepMinutes)
    {
        var m = s.Mood;
        if (m == Mood.Done && s.DoneAt is { } d && (now - d).TotalSeconds > 4) m = Mood.Idle;
        if (m == Mood.Idle && (now - s.LastSeen).TotalMinutes > sleepMinutes) m = Mood.Sleeping;
        return m;
    }
}
