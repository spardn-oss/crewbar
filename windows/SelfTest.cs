using System;
using System.IO;
using System.Text.Json.Nodes;

namespace CrewBar;

/// Plain checks, run with `CrewBar.exe --selftest` (the build script runs it before packaging).
static class SelfTest
{
    static void Check(bool ok, string what) { if (!ok) throw new Exception("selftest failed: " + what); }

    static JsonObject Ev(string name, string id, string? tool = null, string? msg = null)
    {
        var o = new JsonObject { ["hook_event_name"] = name, ["session_id"] = id, ["cwd"] = @"C:\work\shop" };
        if (tool != null) o["tool_name"] = tool;
        if (msg != null) o["message"] = msg;
        return o;
    }

    public static int Run()
    {
        try
        {
            var t0 = new DateTime(2026, 12, 2, 10, 0, 0);
            var s = new Sessions();
            s.Apply(Ev("UserPromptSubmit", "A"), t0);
            s.Apply(Ev("PreToolUse", "A", "Bash"), t0);
            Check(s.Shown?.S.Mood == Mood.Running && s.Shown?.S.Name == "shop", "running in shop");

            // A asks permission, then B finishes: A's prompt survives and A is shown.
            s.Apply(Ev("Notification", "A", msg: "Claude needs your permission to use Bash"), t0.AddSeconds(1));
            s.Apply(Ev("Stop", "B"), t0.AddSeconds(2));
            Check(s.Shown?.Id == "A" && s.Shown?.S.Permission != null, "other session cleared the prompt");
            s.Apply(Ev("PostToolUse", "A", "Bash"), t0.AddSeconds(3));
            Check(s.All["A"].Permission == null && s.All["A"].Mood == Mood.Running, "answered on the keyboard");

            // Done fades to idle, then sleep.
            s.Apply(Ev("Stop", "A"), t0.AddSeconds(4));
            Check(Sessions.Look(s.All["A"], t0.AddSeconds(5), 5) == Mood.Done, "done");
            Check(Sessions.Look(s.All["A"], t0.AddSeconds(10), 5) == Mood.Idle, "idle");
            Check(Sessions.Look(s.All["A"], t0.AddMinutes(7), 5) == Mood.Sleeping, "asleep");

            s.ApplyStatus(JsonNode.Parse("{\"rate_limits\":{\"five_hour\":{\"used_percentage\":42,\"resets_at\":1900000000},\"seven_day\":{\"used_percentage\":18,\"resets_at\":1900000000}}}")!.AsObject());
            Check(s.FiveHour?.Used == 42 && s.Weekly?.Used == 18, "usage");

            // Config: mixed skills, bad types keep defaults.
            var c = Config.Parse("{\"skills\":[\"/init\",{\"title\":\"Review\",\"send\":\"/code-review\"}],\"minimal\":\"yes\",\"strip\":false}");
            Check(c.Skills.Count == 2 && c.Skills[1].Title == "Review" && !c.Minimal && !c.Strip, "config parse");
            Check(Config.Parse("not json").ShowUsage, "bad config keeps defaults");

            // Hooks: merged into existing settings, idempotent, removed cleanly.
            var dir = Path.Combine(Path.GetTempPath(), "crewbar-selftest-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "settings.json");
            File.WriteAllText(path, "{\"model\":\"opus\",\"hooks\":{\"Stop\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"mine.cmd\"}]}]}}");
            ClaudeHooks.Install(path);
            ClaudeHooks.Install(path);
            var j = JsonNode.Parse(File.ReadAllText(path))!;
            Check(j["model"]?.ToString() == "opus" && j["hooks"]!["Stop"]!.AsArray().Count == 2, "merge keeps yours, adds ours once");
            Check(File.Exists(path + ".crewbar-backup"), "backup");
            ClaudeHooks.Uninstall(path);
            j = JsonNode.Parse(File.ReadAllText(path))!;
            Check(j["hooks"]!["Stop"]!.AsArray().Count == 1 && j["hooks"]!["PreToolUse"] == null && j["statusLine"] == null, "uninstall");
            Directory.Delete(dir, true);

            Console.WriteLine("selftest: ok");
            return 0;
        }
        catch (Exception e)
        {
            Console.Error.WriteLine(e.Message);
            return 1;
        }
    }
}
