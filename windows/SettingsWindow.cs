using System;
using System.Linq;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace CrewBar;

/// Settings, saved to config.json the moment you change them; the strip on your screen is the
/// live preview (the config watcher applies each change in place).
sealed class SettingsWindow : Window
{
    static readonly FontFamily Ui = new("Segoe UI Variable, Segoe UI");
    readonly StackPanel pane = new() { Margin = new Thickness(24, 20, 24, 20) };
    readonly StackPanel nav = new() { Margin = new Thickness(12) };
    readonly Func<Config> current;
    string section = "General";

    public SettingsWindow(Func<Config> current)
    {
        this.current = current;
        Title = "CrewBar Settings";
        Width = 760; Height = 520;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        FontFamily = Ui;
        Background = Brushes.White;
        var root = new DockPanel();
        var banner = new TextBlock
        {
            Text = "Changes show on your strip right away", Padding = new Thickness(24, 10, 24, 10),
            Foreground = Ink.B(Ink.Muted), Background = Ink.B(Ink.Bar), FontSize = 12,
        };
        DockPanel.SetDock(banner, Dock.Top);
        root.Children.Add(banner);
        var side = new Border { Background = Ink.B(Color.FromRgb(0xF5, 0xF7, 0xFA)), Width = 200, Child = nav,
                                BorderBrush = Ink.B(Color.FromArgb(0x14, 0x11, 0x18, 0x27)), BorderThickness = new Thickness(0, 0, 1, 0) };
        DockPanel.SetDock(side, Dock.Left);
        root.Children.Add(side);
        root.Children.Add(new ScrollViewer { Content = pane, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        Content = root;
        Render();
    }

    public void Refresh() => Dispatcher.Invoke(Render);

    void Render()
    {
        nav.Children.Clear();
        foreach (var s in new[] { "General", "Crew", "Buttons", "Claude Code", "About" })
        {
            var on = s == section;
            var b = new Button
            {
                Content = s, HorizontalContentAlignment = HorizontalAlignment.Left, Padding = new Thickness(10, 6, 10, 6),
                Margin = new Thickness(0, 1, 0, 1), BorderThickness = new Thickness(0), FontSize = 14,
                Background = on ? Ink.B(Color.FromRgb(0xEC, 0xEF, 0xF4)) : Brushes.Transparent,
                Foreground = Ink.B(on ? Color.FromRgb(0x11, 0x18, 0x27) : Color.FromRgb(0x4B, 0x55, 0x65)),
                FontWeight = on ? FontWeights.SemiBold : FontWeights.Normal,
            };
            b.Click += (_, _) => { section = s; Render(); };
            nav.Children.Add(b);
        }
        var c = current();
        pane.Children.Clear();
        pane.Children.Add(new TextBlock { Text = section, FontSize = 22, Margin = new Thickness(0, 0, 0, 12) });
        switch (section)
        {
            case "General":
                Toggle("Show the strip above the taskbar", "The tray icon stays either way", "strip", c.Strip);
                Toggle("Minimal mode", "Still characters, no bobbing", "minimal", c.Minimal);
                Number("Clawd falls asleep after (minutes)", "sleepMinutes", c.SleepMinutes);
                break;
            case "Crew":
                Toggle("Sonu at the end of the strip", "Tap him and he hops", "controlStrip", c.ControlStrip);
                Note("Clawd shows what Claude Code is doing; he stays on.");
                break;
            case "Buttons":
                Note("One button per line: the text it types into Claude, like /code-review. Saved when you leave the box.");
                var box = new TextBox
                {
                    Text = string.Join(Environment.NewLine, c.Skills.Select(s => s.Send)), AcceptsReturn = true,
                    MinHeight = 120, FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 13, Padding = new Thickness(8),
                };
                box.LostFocus += (_, _) =>
                {
                    var lines = box.Text.Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0);
                    Saved(Config.Save("skills", new JsonArray(lines.Select(l => (JsonNode)JsonValue.Create(l)!).ToArray())));
                };
                pane.Children.Add(box);
                break;
            case "Claude Code":
                Toggle("Usage on the strip", "Your 5-hour and weekly use", "showUsage", c.ShowUsage);
                Toggle("Notifications", "Claude needs you, or finished a long task", "notify", c.Notify);
                Number("Only for tasks longer than (seconds)", "notifyAfterSeconds", c.NotifyAfterSeconds);
                break;
            case "About":
                Note("CrewBar " + typeof(SettingsWindow).Assembly.GetName().Version?.ToString(3) + ". Open source, MIT license. Not affiliated with Anthropic.");
                Note("Settings live in " + Config.FilePath + "; editing that file by hand works too.");
                break;
        }
    }

    void Toggle(string label, string sub, string key, bool value)
    {
        var box = new CheckBox { IsChecked = value, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(12, 0, 0, 0) };
        box.Click += (_, _) => Saved(Config.Save(key, JsonValue.Create(box.IsChecked == true)));
        Row(label, sub, box);
    }

    void Number(string label, string key, double value)
    {
        var box = new TextBox { Text = value.ToString(), Width = 64, Padding = new Thickness(4) };
        box.LostFocus += (_, _) => { if (double.TryParse(box.Text, out var v) && v > 0) Saved(Config.Save(key, JsonValue.Create(v))); };
        Row(label, null, box);
    }

    void Row(string label, string? sub, FrameworkElement control)
    {
        var text = new StackPanel();
        text.Children.Add(new TextBlock { Text = label, FontSize = 14 });
        if (sub != null) text.Children.Add(new TextBlock { Text = sub, FontSize = 12, Foreground = Ink.B(Color.FromRgb(0x6B, 0x74, 0x87)) });
        var grid = new DockPanel { Margin = new Thickness(0, 6, 0, 6), LastChildFill = true };
        DockPanel.SetDock(control, Dock.Right);
        grid.Children.Add(control);
        grid.Children.Add(text);
        pane.Children.Add(new Border
        {
            Child = grid, Padding = new Thickness(0, 4, 0, 4),
            BorderBrush = Ink.B(Color.FromArgb(0x14, 0x11, 0x18, 0x27)), BorderThickness = new Thickness(0, 0, 0, 1),
        });
    }

    static void Saved(bool ok)
    {
        if (!ok) MessageBox.Show("config.json has a typo, so nothing was changed. Fix it from About → the config file, then try again.", "CrewBar");
    }

    void Note(string text) => pane.Children.Add(new TextBlock
    {
        Text = text, TextWrapping = TextWrapping.Wrap, FontSize = 13, Margin = new Thickness(0, 4, 0, 8),
        Foreground = Ink.B(Color.FromRgb(0x4B, 0x55, 0x65)),
    });
}
