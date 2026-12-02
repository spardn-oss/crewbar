using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace CrewBar;

static class Ink
{
    public static readonly Color Bar = Color.FromRgb(0x0B, 0x0D, 0x14);
    public static readonly Color Chip = Color.FromRgb(0x1A, 0x1E, 0x28);
    public static readonly Color Text = Color.FromRgb(0xEE, 0xF0, 0xF5);
    public static readonly Color Muted = Color.FromRgb(0xA3, 0xA9, 0xB8);
    public static readonly Color Cobalt = Color.FromRgb(0x2B, 0x5F, 0xD9);
    public static readonly Color Lamp = Color.FromRgb(0xFF, 0xB5, 0x47);
    public static readonly Color Clay = Color.FromRgb(0xD9, 0x77, 0x57);
    public static readonly Color SonuGrey = Color.FromRgb(0xB9, 0xBC, 0xC2);
    public static readonly Color Good = Color.FromRgb(0x4C, 0xC3, 0x8A);
    public static readonly Color Bad = Color.FromRgb(0xE5, 0x48, 0x4D);
    public static SolidColorBrush B(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }
}

/// Clawd in pixels: bobs while Claude works, "?" when Claude needs you, a flag when done, z z when asleep.
sealed class ClawdView : Canvas
{
    public Mood Mood { get; set; } = Mood.Idle;
    public bool Still { get; set; }
    readonly Canvas body = new();
    readonly TextBlock sign = new() { FontWeight = FontWeights.Bold, FontSize = 13 };
    double t;

    public ClawdView()
    {
        Width = 44; Height = 34;
        void R(double x, double y, double w, double h, Color c)
        {
            var r = new Rectangle { Width = w * 2, Height = h * 2, Fill = Ink.B(c) };
            SetLeft(r, x * 2); SetTop(r, y * 2); body.Children.Add(r);
        }
        R(2, 2, 16, 10, Ink.Clay); R(0, 5, 2, 3, Ink.Clay); R(18, 5, 2, 3, Ink.Clay);
        R(5, 5, 2, 2, Color.FromRgb(0x14, 0x14, 0x14)); R(13, 5, 2, 2, Color.FromRgb(0x14, 0x14, 0x14));
        foreach (var x in new[] { 3, 7, 11, 15 }) R(x, 12, 2, 4, Ink.Clay);
        body.RenderTransform = new TranslateTransform();
        Children.Add(body);
        SetLeft(sign, 36); SetTop(sign, -4);
        Children.Add(sign);
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(80) };
        timer.Tick += (_, _) => Tick();
        timer.Start();
    }

    void Tick()
    {
        t += 0.08;
        var working = Mood is Mood.Thinking or Mood.Researching or Mood.Editing or Mood.Running or Mood.Skills or Mood.Agents or Mood.Compacting;
        var y = Still ? 0 : working ? Math.Abs(Math.Sin(t * 6)) * -3 : Mood == Mood.Asking ? Math.Abs(Math.Sin(t * 4)) * -4 : Math.Sin(t * 1.5) * 0.8;
        ((TranslateTransform)body.RenderTransform).Y = y;
        body.Opacity = Mood == Mood.Sleeping ? 0.6 : 1;
        (sign.Text, sign.Foreground) = Mood switch
        {
            Mood.Asking => ("?", Ink.B(Ink.Lamp)),
            Mood.Done => ("✓", Ink.B(Ink.Good)),
            Mood.Sleeping => ("z", Ink.B(Ink.Muted)),
            _ => ("", Ink.B(Ink.Text)),
        };
    }
}

/// Sonu, the grey drop with a curl: breathes, blinks now and then, and hops when tapped.
sealed class SonuView : Canvas
{
    readonly Ellipse leftEye = Eye(), rightEye = Eye();
    readonly Canvas body = new();
    double t, hop;
    readonly Random rng = new();
    int blink;

    static Ellipse Eye() => new() { Width = 3, Height = 3.6, Fill = Ink.B(Color.FromRgb(0x1A, 0x1C, 0x2B)) };

    public SonuView()
    {
        Width = 30; Height = 34;
        var grey = Ink.B(Ink.SonuGrey);
        body.Children.Add(new Path
        {
            Data = Geometry.Parse("M20 9 C18 4 22 1 25 3 C28 5 26 9 23 8"),
            Stroke = grey, StrokeThickness = 2.4, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
        });
        body.Children.Add(new Path { Data = Geometry.Parse("M20 8 C27 16 34 22 34 30 C34 38 27 43 20 43 C13 43 6 38 6 30 C6 22 13 16 20 8 Z"), Fill = grey });
        SetLeft(leftEye, 13.5); SetTop(leftEye, 29.2); SetLeft(rightEye, 23.5); SetTop(rightEye, 29.2);
        body.Children.Add(leftEye); body.Children.Add(rightEye);
        body.RenderTransform = new TransformGroup
        {
            Children = { new ScaleTransform(0.72, 0.72), new TranslateTransform(0, 0) },
        };
        Children.Add(body);
        Cursor = System.Windows.Input.Cursors.Hand;
        MouseLeftButtonDown += (_, e) => { hop = 1; e.Handled = true; };   // handled, so it doesn't start a strip drag
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(60) };
        timer.Tick += (_, _) => Tick();
        timer.Start();
    }

    void Tick()
    {
        t += 0.06;
        var g = (TransformGroup)body.RenderTransform;
        var breath = 1 + Math.Sin(t * 1.4) * 0.02;
        ((ScaleTransform)g.Children[0]).ScaleY = 0.72 * breath;
        hop = Math.Max(0, hop - 0.06);
        ((TranslateTransform)g.Children[1]).Y = -Math.Sin(hop * Math.PI) * 6;
        if (blink > 0) blink--;
        else if (rng.NextDouble() < 0.01) blink = 3;
        leftEye.Height = rightEye.Height = blink > 0 ? 0.8 : 3.6;
    }
}
