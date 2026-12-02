using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;

namespace CrewBar;

/// The bar, floating just above the taskbar: Clawd, the session and its step, answer or shortcut
/// buttons, usage, and Sonu at the right end. It stays on top but never takes the keyboard, so a
/// click on it types into the terminal you were in. Drag its background to move it.
sealed class StripWindow : Window
{
    public readonly ClawdView Clawd = new();
    public readonly SonuView Sonu = new();
    readonly TextBlock title = Label(13, Ink.Text, FontWeights.SemiBold);
    readonly TextBlock step = Label(12, Ink.Muted);
    readonly StackPanel buttons = new() { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
    readonly TextBlock usage = Label(12, Ink.Muted);
    readonly StackPanel row = new() { Orientation = Orientation.Horizontal };
    bool placed;
    string? shownButtons;

    public StripWindow()
    {
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        Topmost = true;
        ShowInTaskbar = false;
        ShowActivated = false;
        ResizeMode = ResizeMode.NoResize;
        title.MaxWidth = 260; step.MaxWidth = 260;
        usage.FontFamily = new FontFamily("Cascadia Mono, Consolas");
        usage.Margin = new Thickness(10, 0, 6, 0);
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(8, 0, 10, 0) };
        text.Children.Add(title); text.Children.Add(step);
        foreach (UIElement e in new UIElement[] { Clawd, text, buttons, usage, Sonu }) row.Children.Add(e);
        Content = new Border
        {
            Background = Ink.B(Ink.Bar), CornerRadius = new CornerRadius(10), Padding = new Thickness(10, 6, 10, 6),
            BorderBrush = Ink.B(Color.FromArgb(0x22, 0xEE, 0xF0, 0xF5)), BorderThickness = new Thickness(1),
            Child = row,
        };
        MouseLeftButtonDown += (_, e) => { if (e.ButtonState == MouseButtonState.Pressed) DragMove(); };
        SourceInitialized += (_, _) =>
        {
            var h = new WindowInteropHelper(this).Handle;
            SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x08000000 | 0x80);   // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW
        };
    }

    static TextBlock Label(double size, Color c, FontWeight? w = null) => new()
    {
        FontFamily = new FontFamily("Segoe UI Variable, Segoe UI"), FontSize = size, Foreground = Ink.B(c),
        FontWeight = w ?? FontWeights.Normal, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center,
    };

    /// Bottom centre, just above the taskbar, the first time; after that it keeps its centre where you left it.
    void Place(double w, double h)
    {
        var area = SystemParameters.WorkArea;
        double mid = placed ? Left + Width / 2 : area.Left + area.Width / 2;
        if (!placed) Top = area.Bottom - h - 10;
        Width = w; Height = h;
        Left = Math.Max(area.Left, mid - w / 2);
        placed = true;
    }

    public sealed record ButtonSpec(string Text, Action OnClick, bool Primary = false, bool Danger = false);

    public void Show(string titleText, string stepText, IEnumerable<ButtonSpec> specs, string usageText, bool sonu)
    {
        title.Text = titleText;
        step.Text = stepText;
        step.Visibility = string.IsNullOrEmpty(stepText) ? Visibility.Collapsed : Visibility.Visible;
        // Rebuilt only when they change: the bar redraws every second, and a click must not land mid-rebuild.
        var list = new List<ButtonSpec>(specs);
        var key = string.Join("\u0001", list.ConvertAll(b => b.Text));
        if (key != shownButtons)
        {
            shownButtons = key;
            buttons.Children.Clear();
            foreach (var b in list) buttons.Children.Add(Chip(b));
        }
        usage.Text = usageText;
        usage.Visibility = string.IsNullOrEmpty(usageText) ? Visibility.Collapsed : Visibility.Visible;
        Sonu.Visibility = sonu ? Visibility.Visible : Visibility.Collapsed;
        // Sized by hand: SizeToContent stopped growing the layered window when its content changed.
        var root = (FrameworkElement)Content;
        root.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        var d = root.DesiredSize;
        if (!placed || Math.Abs(d.Width - Width) > 0.5 || Math.Abs(d.Height - Height) > 0.5) Place(Math.Ceiling(d.Width), Math.Ceiling(d.Height));
    }

    static Button Chip(ButtonSpec b)
    {
        var bg = b.Primary ? Ink.Cobalt : b.Danger ? Color.FromRgb(0x5A, 0x22, 0x26) : Ink.Chip;
        var tpl = new ControlTemplate(typeof(Button));
        var border = new FrameworkElementFactory(typeof(Border));
        border.SetValue(Border.BackgroundProperty, Ink.B(bg));
        border.SetValue(Border.CornerRadiusProperty, new CornerRadius(6));
        border.SetValue(Border.PaddingProperty, new Thickness(10, 4, 10, 4));
        var content = new FrameworkElementFactory(typeof(ContentPresenter));
        border.AppendChild(content);
        tpl.VisualTree = border;
        var btn = new Button
        {
            Content = new TextBlock { Text = b.Text, Foreground = Ink.B(Ink.Text), FontSize = 12, FontFamily = new FontFamily("Segoe UI Variable, Segoe UI") },
            Template = tpl, Margin = new Thickness(3, 0, 3, 0), Cursor = Cursors.Hand, Focusable = false,
        };
        btn.Click += (_, _) => b.OnClick();
        return btn;
    }

    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
}
