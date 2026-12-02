using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.Json.Nodes;
using System.Threading;
using System.Windows;
using System.Windows.Threading;
using Forms = System.Windows.Forms;
using Drawing = System.Drawing;

namespace CrewBar;

/// CrewBar for Windows: a tray icon, the floating strip, live settings. Claude Code's hooks post to
/// HookServer; ~/.crewbar/config.json is watched and applied in place, with no restart.
static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        if (args.Contains("--install-hooks")) { ClaudeHooks.Install(ClaudeHooks.SettingsPath); WriteStarterConfig(); return 0; }
        if (args.Contains("--uninstall-hooks")) { ClaudeHooks.Uninstall(ClaudeHooks.SettingsPath); return 0; }
        if (args.Contains("--selftest")) return SelfTest.Run();
        using var single = new Mutex(true, "dev.crewbar.app", out var first);
        if (!first)
        {
            // Already running: "CrewBar Settings" from the Start menu asks that copy to open its window.
            if (args.Contains("--settings"))
                try
                {
                    using var http = new System.Net.Http.HttpClient();
                    http.DefaultRequestHeaders.Add("X-CrewBar", "1");
                    http.PostAsync(HookServer.Url("settings"), new System.Net.Http.StringContent("{}")).Wait(2000);
                }
                catch (Exception) { }
            return 0;
        }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        var crew = new Crew(app);
        app.Startup += (_, _) => crew.Start(args.Contains("--settings"));
        return app.Run();
    }

    static void WriteStarterConfig()
    {
        if (File.Exists(Config.FilePath)) return;
        Directory.CreateDirectory(Config.Directory);
        File.WriteAllText(Config.FilePath, "{\n  \"skills\": [\"/code-review\", \"/simplify\", \"/init\"],\n  \"showUsage\": true\n}\n");
    }
}

sealed class Crew
{
    readonly Application app;
    readonly Sessions sessions = new();
    Config config = Config.Load();
    StripWindow? strip;
    SettingsWindow? settings;
    Forms.NotifyIcon? tray;
    FileSystemWatcher? watcher;
    readonly HashSet<string> notified = new();
    string? startProblem;

    public Crew(Application app) { this.app = app; }

    public void Start(bool openSettings)
    {
        strip = new StripWindow();
        if (!new HookServer((path, json) => app.Dispatcher.BeginInvoke(() =>
        {
            try { OnMessage(path, json); } catch (Exception) { /* an odd payload never takes the bar down */ }
        })).Start())
            startProblem = "Another CrewBar is already using port " + HookServer.Port + "; this one won't see Claude.";
        SetUpTray();
        if (startProblem != null) tray!.ShowBalloonTip(6000, "CrewBar", startProblem, Forms.ToolTipIcon.Warning);
        WatchConfig();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        timer.Tick += (_, _) => Render();
        timer.Start();
        Render();
        if (openSettings) OpenSettings();
    }

    void OnMessage(string path, JsonObject json)
    {
        var now = DateTime.Now;
        if (path == "settings") { OpenSettings(); return; }
        if (path == "status") sessions.ApplyStatus(json);
        else
        {
            sessions.Apply(json, now);
            Notify(json, now);
        }
        Render();
    }

    void Notify(JsonObject e, DateTime now)
    {
        if (!config.Notify || tray == null) return;
        var name = e["hook_event_name"]?.ToString();
        var id = e["session_id"]?.ToString() ?? "";
        if (!sessions.All.TryGetValue(id, out var s)) return;
        if (name == "Notification" && s.Permission != null && notified.Add("ask" + id + s.Permission))
            tray.ShowBalloonTip(5000, "Claude needs you · " + s.Name, s.Permission, Forms.ToolTipIcon.Info);
        else if (name == "Stop" && s.TurnStart is { } start && (now - start).TotalSeconds >= config.NotifyAfterSeconds)
            tray.ShowBalloonTip(4000, "Claude finished · " + s.Name, $"{s.Steps} steps in {(int)(now - start).TotalMinutes}m {(now - start).Seconds}s", Forms.ToolTipIcon.Info);
        if (name == "UserPromptSubmit") notified.RemoveWhere(k => k.StartsWith("ask" + id));
    }

    string UsageText()
    {
        if (!config.ShowUsage || sessions.FiveHour is not { } f || f.ResetsAt < DateTime.Now) return "";
        var w = sessions.Weekly is { } wk && wk.ResetsAt > DateTime.Now ? $" · wk {wk.Used:0}%" : "";
        return $"5h {f.Used:0}%{w}";
    }

    void Render()
    {
        if (strip == null) return;
        var now = DateTime.Now;
        sessions.Prune(config.StaleMinutes, now);
        var shown = sessions.Shown;
        var buttons = new List<StripWindow.ButtonSpec>();
        string title, step;
        if (shown is { } sh)
        {
            var s = sh.S;
            var mood = Sessions.Look(s, now, config.SleepMinutes);
            strip.Clawd.Mood = mood;
            title = s.Name;
            if (s.Permission != null)
            {
                step = "Needs you: " + s.Permission.Replace("Claude needs your permission to use ", "");
                buttons.Add(new("Allow once", () => Answer(sh.Id, "1"), Primary: true));
                buttons.Add(new("Always", () => Answer(sh.Id, "2")));
                buttons.Add(new("Reject", () => { KeySender.Tap(KeySender.Escape); sessions.Answered(sh.Id); Render(); }, Danger: true));
            }
            else if (s.Question != null)
            {
                step = s.Question;
                var n = 1;
                foreach (var o in s.Options.Take(4)) { var key = (n++).ToString(); buttons.Add(new(o, () => Answer(sh.Id, key))); }
            }
            else
            {
                step = mood == Mood.Sleeping ? "Asleep" : mood == Mood.Idle ? "Your turn" : s.Step ?? "";
                if (!config.Minimal && mood is Mood.Idle or Mood.Done or Mood.Sleeping)
                    foreach (var k in config.Skills) buttons.Add(new(k.Title, () => KeySender.Type(k.Send, pressReturn: true)));
            }
        }
        else
        {
            strip.Clawd.Mood = Mood.Sleeping;
            title = "Claude Code";
            step = "Start claude in a terminal";
        }
        strip.Clawd.Still = config.Minimal;
        strip.Show(title, config.Minimal ? (shown?.S.Permission != null ? step : "") : step, buttons, UsageText(), config.ControlStrip);
        if (config.Strip && !strip.IsVisible) strip.Show();
        if (!config.Strip && strip.IsVisible) strip.Hide();
        if (tray != null)
        {
            var tip = "CrewBar" + (UsageText() is { Length: > 0 } u ? " · " + u : "");
            tray.Text = tip.Length > 63 ? tip[..63] : tip;
        }
    }

    void Answer(string id, string key)
    {
        KeySender.Type(key);
        sessions.Answered(id);
        Render();
    }

    void SetUpTray()
    {
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("Settings…", null, (_, _) => OpenSettings());
        menu.Items.Add("Show strip", null, (_, _) => Config.Save("strip", JsonValue.Create(!config.Strip)));
        menu.Items.Add("Minimal mode", null, (_, _) => Config.Save("minimal", JsonValue.Create(!config.Minimal)));
        menu.Items.Add("Open config folder", null, (_, _) => Process.Start("explorer.exe", Config.Directory));
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add("Quit CrewBar", null, (_, _) => { tray!.Visible = false; app.Shutdown(); });
        menu.Opening += (_, _) =>
        {
            ((Forms.ToolStripMenuItem)menu.Items[1]).Checked = config.Strip;
            ((Forms.ToolStripMenuItem)menu.Items[2]).Checked = config.Minimal;
        };
        tray = new Forms.NotifyIcon { Icon = SonuIcon(), Text = "CrewBar", ContextMenuStrip = menu, Visible = true };
        tray.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) OpenSettings(); };
    }

    void OpenSettings()
    {
        if (settings is { IsLoaded: true }) { settings.Activate(); return; }
        settings = new SettingsWindow(() => config);
        settings.Show();
        settings.Activate();
    }

    /// config.json changed: apply it in place (no restart).
    void WatchConfig()
    {
        Directory.CreateDirectory(Config.Directory);
        watcher = new FileSystemWatcher(Config.Directory, "config.json")
        {
            NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.FileName | NotifyFilters.Size,
            EnableRaisingEvents = true,
        };
        DispatcherTimer? debounce = null;
        void Changed(object? _, FileSystemEventArgs __) => app.Dispatcher.BeginInvoke(() =>
        {
            debounce?.Stop();
            debounce = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(150) };
            debounce.Tick += (_, _) => { debounce!.Stop(); config = Config.Load(); Render(); settings?.Refresh(); };
            debounce.Start();
        });
        watcher.Changed += Changed;
        watcher.Created += Changed;
        watcher.Renamed += (s, e) => Changed(s, e);
    }

    /// The tray icon: Sonu, drawn at 32 px.
    static Drawing.Icon SonuIcon()
    {
        using var bmp = new Drawing.Bitmap(32, 32);
        using (var g = Drawing.Graphics.FromImage(bmp))
        {
            g.SmoothingMode = Drawing.Drawing2D.SmoothingMode.AntiAlias;
            g.ScaleTransform(0.72f, 0.72f);
            using var grey = new Drawing.SolidBrush(Drawing.Color.FromArgb(0xB9, 0xBC, 0xC2));
            using var path = new Drawing.Drawing2D.GraphicsPath();
            path.AddBezier(20, 8, 27, 16, 34, 22, 34, 30);
            path.AddBezier(34, 30, 34, 38, 27, 43, 20, 43);
            path.AddBezier(20, 43, 13, 43, 6, 38, 6, 30);
            path.AddBezier(6, 30, 6, 22, 13, 16, 20, 8);
            g.FillPath(grey, path);
            using var pen = new Drawing.Pen(grey, 2.6f) { StartCap = Drawing.Drawing2D.LineCap.Round, EndCap = Drawing.Drawing2D.LineCap.Round };
            g.DrawBezier(pen, 20, 9, 18, 4, 22, 1, 25, 3);
            using var eye = new Drawing.SolidBrush(Drawing.Color.FromArgb(0x1A, 0x1C, 0x2B));
            g.FillEllipse(eye, 12, 27.4f, 6, 7.2f);
            g.FillEllipse(eye, 22, 27.4f, 6, 7.2f);
        }
        return Drawing.Icon.FromHandle(bmp.GetHicon());
    }
}
