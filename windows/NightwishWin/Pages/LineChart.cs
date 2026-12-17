using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>A light line chart (time on the x axis), drawn directly so it needs no chart library.</summary>
public sealed class LineChart : FrameworkElement
{
    public sealed record Series(string Name, Color Color, IReadOnlyList<(DateTime Time, double Value)> Points, bool Fill = false);

    private IReadOnlyList<Series> _series = [];
    public double? FixedMax { get; set; }
    public string Unit { get; set; } = "";

    public IReadOnlyList<Series> Data
    {
        get => _series;
        set { _series = value; InvalidateVisual(); }
    }

    public static readonly Color[] Palette =
    [
        Color.FromRgb(0xE8, 0xB6, 0x40), Color.FromRgb(0x3B, 0x8E, 0xEA), Color.FromRgb(0x2E, 0xA0, 0x43), Color.FromRgb(0xD0, 0x5C, 0xE3),
        Color.FromRgb(0xF0, 0x71, 0x78), Color.FromRgb(0x39, 0xC5, 0xBB), Color.FromRgb(0xF0, 0x88, 0x3E), Color.FromRgb(0x8B, 0x94, 0x9E),
        Color.FromRgb(0x6E, 0x40, 0xC9), Color.FromRgb(0xA3, 0xBE, 0x3C), Color.FromRgb(0xE3, 0x5D, 0x9C), Color.FromRgb(0x58, 0xA6, 0xFF),
    ];

    protected override void OnRender(DrawingContext dc)
    {
        var w = ActualWidth;
        var h = ActualHeight;
        if (w < 60 || h < 40) return;
        var text = (Brush?)TryFindResource("TextFillColorSecondaryBrush") ?? Brushes.Gray;
        var gridPen = new Pen(new SolidColorBrush(Color.FromArgb(40, 128, 128, 128)), 1);
        var typeface = new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal, FontWeights.Normal, FontStretches.Normal);
        var dpi = VisualTreeHelper.GetDpi(this).PixelsPerDip;
        FormattedText Label(string s) => new(s, CultureInfo.CurrentCulture, FlowDirection.LeftToRight, typeface, 11, text, dpi);

        var all = _series.SelectMany(s => s.Points).ToList();
        if (all.Count == 0)
        {
            var t = Label(Loc.L("No data yet", "Noch keine Daten"));
            dc.DrawText(t, new Point((w - t.Width) / 2, (h - t.Height) / 2));
            return;
        }
        var min = all.Min(p => p.Time);
        var max = all.Max(p => p.Time);
        if (max <= min) max = min.AddMinutes(1);
        var top = FixedMax ?? Nice(Math.Max(1, all.Max(p => p.Value)));

        const double left = 36, bottom = 20, right = 8, topPad = 6;
        var pw = w - left - right;
        var ph = h - bottom - topPad;
        for (var i = 0; i <= 4; i++)
        {
            var y = topPad + ph - ph * i / 4;
            dc.DrawLine(gridPen, new Point(left, y), new Point(w - right, y));
            var v = top * i / 4;
            var l = Label(v.ToString(v < 10 && v % 1 != 0 ? "0.#" : "0") + Unit);
            dc.DrawText(l, new Point(left - l.Width - 6, y - l.Height / 2));
        }
        var span = max - min;
        var fmt = span.TotalHours > 48 ? (Loc.German ? "dd.MM." : "MMM d") : "HH:mm";
        for (var i = 0; i <= 4; i++)
        {
            var t = min + TimeSpan.FromTicks(span.Ticks * i / 4);
            var l = Label(t.ToString(fmt));
            var x = left + pw * i / 4 - l.Width / 2;
            dc.DrawText(l, new Point(Math.Clamp(x, left - 10, w - l.Width), h - bottom + 4));
        }

        foreach (var s in _series)
        {
            if (s.Points.Count == 0) continue;
            Point P((DateTime Time, double Value) p) => new(left + pw * ((p.Time - min).Ticks / (double)span.Ticks), topPad + ph - ph * Math.Min(1, p.Value / top));
            var geo = new StreamGeometry();
            using (var g = geo.Open())
            {
                g.BeginFigure(P(s.Points[0]), false, false);
                g.PolyLineTo(s.Points.Skip(1).Select(P).ToList(), true, true);
            }
            geo.Freeze();
            if (s.Fill)
            {
                var area = new StreamGeometry();
                using (var g = area.Open())
                {
                    g.BeginFigure(new Point(P(s.Points[0]).X, topPad + ph), true, true);
                    g.PolyLineTo(s.Points.Select(P).Append(new Point(P(s.Points[^1]).X, topPad + ph)).ToList(), false, true);
                }
                area.Freeze();
                dc.DrawGeometry(new SolidColorBrush(Color.FromArgb(60, s.Color.R, s.Color.G, s.Color.B)), null, area);
            }
            dc.DrawGeometry(null, new Pen(new SolidColorBrush(s.Color), 1.8) { LineJoin = PenLineJoin.Round }, geo);
        }
    }

    private static double Nice(double v)
    {
        var e = Math.Pow(10, Math.Floor(Math.Log10(v)));
        foreach (var m in new[] { 1, 2, 2.5, 5, 10 }) if (m * e >= v) return m * e;
        return 10 * e;
    }
}
