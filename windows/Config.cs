using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace CrewBar;

/// The same ~/.crewbar/config.json as the Mac app (keys it doesn't know are kept when saving).
public sealed class Config
{
    public sealed record Skill(string Title, string Send);

    public List<Skill> Skills { get; init; } = new()
    {
        new("Review", "/code-review"), new("Simplify", "/simplify"), new("Init", "/init"),
    };
    public bool ShowUsage { get; init; } = true;
    public bool Minimal { get; init; }
    public bool Notify { get; init; } = true;
    public double NotifyAfterSeconds { get; init; } = 20;
    public double SleepMinutes { get; init; } = 5;
    public double StaleMinutes { get; init; } = 30;
    /// The pet at the right end of the bar (the Mac's Control Strip item).
    public bool ControlStrip { get; init; } = true;
    /// Show the floating strip (the tray icon stays either way).
    public bool Strip { get; init; } = true;

    public static string Directory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".crewbar");
    public static string FilePath => Path.Combine(Directory, "config.json");

    public static Config Load() => Parse(File.Exists(FilePath) ? SafeRead(FilePath) : "{}");

    private static string SafeRead(string path)
    {
        // An editor may be mid-save: a few quick retries beat a crash.
        for (var i = 0; ; i++)
        {
            try { return File.ReadAllText(path); }
            catch (IOException) when (i < 5) { System.Threading.Thread.Sleep(60); }
        }
    }

    /// Tolerant: a missing or mistyped key keeps its default.
    public static Config Parse(string json)
    {
        JsonObject o;
        try { o = JsonNode.Parse(json) as JsonObject ?? new JsonObject(); }
        catch (JsonException) { o = new JsonObject(); }
        var d = new Config();
        bool B(string k, bool def) => o[k] is JsonValue v && v.TryGetValue(out bool b) ? b : def;
        double D(string k, double def) => o[k] is JsonValue v && v.TryGetValue(out double x) ? x : def;
        var skills = d.Skills;
        if (o["skills"] is JsonArray arr)
        {
            skills = new List<Skill>();
            foreach (var n in arr)
            {
                if (n is JsonValue s && s.TryGetValue(out string? text) && !string.IsNullOrWhiteSpace(text))
                    skills.Add(new Skill(text, text));
                else if (n is JsonObject so && so["send"] is JsonValue sv && sv.TryGetValue(out string? send))
                    skills.Add(new Skill(so["title"] is JsonValue tv && tv.TryGetValue(out string? t) ? t : send, send));
            }
        }
        return new Config
        {
            Skills = skills,
            ShowUsage = B("showUsage", d.ShowUsage),
            Minimal = B("minimal", d.Minimal),
            Notify = B("notify", d.Notify),
            NotifyAfterSeconds = D("notifyAfterSeconds", d.NotifyAfterSeconds),
            SleepMinutes = D("sleepMinutes", d.SleepMinutes),
            StaleMinutes = D("staleMinutes", d.StaleMinutes),
            ControlStrip = B("controlStrip", d.ControlStrip),
            Strip = B("strip", d.Strip),
        };
    }

    /// Sets one key in config.json, keeping every other key (including ones only the Mac app uses).
    /// False (nothing written) when config.json exists but has a typo: a save must never wipe it.
    public static bool Save(string key, JsonNode? value)
    {
        System.IO.Directory.CreateDirectory(Directory);
        JsonObject o;
        if (!File.Exists(FilePath)) o = new JsonObject();
        else
        {
            try { o = JsonNode.Parse(SafeRead(FilePath)) as JsonObject ?? throw new JsonException(); }
            catch (JsonException) { return false; }
        }
        o[key] = value;
        var tmp = FilePath + ".tmp";
        File.WriteAllText(tmp, o.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
        File.Move(tmp, FilePath, overwrite: true);
        return true;
    }
}
