using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace CrewBar;

/// Adds CrewBar's hooks to ~/.claude/settings.json (merged, never clobbered; the first time it
/// keeps a backup), and takes them out again on uninstall. Same events as the Mac installer.
public static class ClaudeHooks
{
    public static readonly string[] Events =
        { "SessionStart", "SessionEnd", "Notification", "Stop", "UserPromptSubmit", "PreToolUse",
          "PostToolUse", "PostToolUseFailure", "PreCompact" };

    // Full path: cmd.exe looks in the current (project) folder first, where a planted curl.exe would run.
    static string Curl => "\"" + Path.Combine(Environment.SystemDirectory, "curl.exe").Replace('\\', '/') + "\"";
    public static string HookCommand => $"{Curl} -s -m 1 -H \"X-CrewBar: 1\" --data-binary @- {HookServer.Url("hook")}";
    public static string StatusCommand => $"{Curl} -s -m 1 -H \"X-CrewBar: 1\" --data-binary @- {HookServer.Url("status")}";

    public static string SettingsPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".claude", "settings.json");

    static readonly JsonSerializerOptions Indented = new() { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    public static void Install(string path)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        if (File.Exists(path) && !File.Exists(path + ".crewbar-backup")) File.Copy(path, path + ".crewbar-backup");
        var s = Read(path);
        RemoveOurs(s);   // an older CrewBar's hooks are replaced, never doubled
        var hooks = s["hooks"] as JsonObject ?? new JsonObject();
        s["hooks"] = hooks;
        foreach (var ev in Events)
        {
            var list = hooks[ev] as JsonArray ?? new JsonArray();
            hooks[ev] = list;
            list.Add(new JsonObject
                {
                    ["hooks"] = new JsonArray(new JsonObject { ["type"] = "command", ["command"] = HookCommand, ["timeout"] = 2 }),
                });
        }
        // Usage numbers come from the status line; an existing status line of yours is left alone.
        if (s["statusLine"] == null)
            s["statusLine"] = new JsonObject { ["type"] = "command", ["command"] = StatusCommand };
        Write(path, s);
    }

    public static void Uninstall(string path)
    {
        if (!File.Exists(path)) return;
        var s = Read(path);
        RemoveOurs(s);
        Write(path, s);
    }

    /// CrewBar's entries, from this or any earlier version: their command posts to our port.
    static bool Ours(JsonNode? cmd) => cmd?.ToString().Contains($"localhost:{HookServer.Port}/") == true;

    static void RemoveOurs(JsonObject s)
    {
        if (s["hooks"] is JsonObject hooks)
            foreach (var ev in Events)
                if (hooks[ev] is JsonArray list)
                {
                    foreach (var e in list.Where(e => (e?["hooks"] as JsonArray)?.Any(h => Ours(h?["command"])) == true).ToList())
                        list.Remove(e);
                    if (list.Count == 0) hooks.Remove(ev);
                }
        if (Ours(s["statusLine"]?["command"])) s.Remove("statusLine");
    }

    /// Throws on a settings.json that isn't a JSON object, so it is never overwritten.
    static JsonObject Read(string path) =>
        !File.Exists(path) ? new JsonObject()
        : JsonNode.Parse(File.ReadAllText(path)) as JsonObject ?? throw new InvalidDataException(path + " is not a JSON object");

    static void Write(string path, JsonObject s)
    {
        File.WriteAllText(path + ".tmp", s.ToJsonString(Indented));
        File.Move(path + ".tmp", path, overwrite: true);
    }
}
