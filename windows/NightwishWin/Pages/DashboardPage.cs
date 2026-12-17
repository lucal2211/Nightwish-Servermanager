using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Threading;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>The machine at a glance: CPU, RAM, servers and players, load history, players over time, drives, and what needs attention.</summary>
public sealed class DashboardPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly UniformGrid _tiles = new() { Columns = 3 };
    private readonly LineChart _load = new() { Height = 170, FixedMax = 100, Unit = " %" };
    private readonly LineChart _players = new() { Height = 170 };
    private readonly StackPanel _attention = new();
    private readonly StackPanel _drives = new();
    private readonly StackPanel _playersCard = new();
    private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromSeconds(10) };
    private JsonNode _system = new JsonObject();
    private int _hours = 24;

    public string Title => Loc.L("Dashboard", "Dashboard");
    public string Subtitle => _model.Me.Length > 0 ? Loc.L($"Welcome, {_model.Me}", $"Willkommen, {_model.Me}") : "";
    public FrameworkElement? Toolbar => null;

    public DashboardPage()
    {
        var p = new StackPanel();
        p.Children.Add(_tiles);
        _tiles.SizeChanged += (_, e) => _tiles.Columns = Math.Clamp((int)(e.NewSize.Width / 215), 1, 6);
        p.Children.Add(_attention);

        var charts = new Grid { Margin = new Thickness(0, 4, 0, 0) };
        charts.ColumnDefinitions.Add(new ColumnDefinition());
        charts.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(12) });
        charts.ColumnDefinitions.Add(new ColumnDefinition());
        var loadCard = new StackPanel();
        loadCard.Children.Add(Legend(Loc.L("Load (last 30 minutes)", "Auslastung (letzte 30 Minuten)"), ("CPU", LineChart.Palette[1]), ("RAM", LineChart.Palette[0])));
        loadCard.Children.Add(_load);
        charts.Children.Add(Ui.Card(loadCard));

        var periods = new ComboBox { Width = 120, HorizontalAlignment = HorizontalAlignment.Right };
        foreach (var (h, t) in new[] { (24, "24 h"), (24 * 7, Loc.L("7 days", "7 Tage")), (24 * 30, Loc.L("30 days", "30 Tage")) })
            periods.Items.Add(new ComboBoxItem { Content = t, Tag = h });
        periods.SelectedIndex = 0;
        periods.SelectionChanged += async (_, _) => { _hours = (int)((ComboBoxItem)periods.SelectedItem).Tag; await LoadPlayers(); };
        var head = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
        DockPanel.SetDock(periods, Dock.Right);
        head.Children.Add(periods);
        head.Children.Add(Ui.Text(Loc.L("Players on ARK", "Spieler auf ARK"), 14, bold: true));
        _playersCard.Children.Add(head);
        _playersCard.Children.Add(_players);
        var pc = Ui.Card(_playersCard);
        Grid.SetColumn(pc, 2);
        charts.Children.Add(pc);
        if (!_model.GamesShown.Contains("ark")) { pc.Visibility = Visibility.Collapsed; Grid.SetColumnSpan(charts.Children[0], 3); }
        p.Children.Add(charts);

        p.Children.Add(Ui.Section(Loc.L("Drives", "Laufwerke")));
        p.Children.Add(_drives);
        Content = Ui.Scroll(p);

        _timer.Tick += async (_, _) => await LoadSystem();
        Loaded += async (_, _) =>
        {
            Render();
            _timer.Start();
            await LoadSystem();
            await LoadPlayers();
        };
    }

    private static UIElement Legend(string title, params (string Name, Color Color)[] items)
    {
        var d = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
        var l = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var (n, c) in items)
        {
            l.Children.Add(new System.Windows.Shapes.Rectangle { Width = 10, Height = 3, Fill = new SolidColorBrush(c), Margin = new Thickness(12, 0, 6, 0), VerticalAlignment = VerticalAlignment.Center });
            l.Children.Add(Ui.Caption(n));
        }
        DockPanel.SetDock(l, Dock.Right);
        d.Children.Add(l);
        d.Children.Add(Ui.Text(title, 14, bold: true));
        return d;
    }

    public void ServersChanged() => Render();
    public void Leave() => _timer.Stop();

    private void Render()
    {
        _tiles.Children.Clear();
        var s = _model.Servers;
        Tile("", "CPU", Pct(_system["cpu"]), J.Dbl(_system["cpu"]) / 100, $"{J.Str(_system["kerne"])} " + Loc.L("threads", "Threads"));
        Tile("", "RAM", J.Str(_system["ramBelegtGB"]) is { Length: > 0 } r ? $"{r} / {J.Str(_system["ramGesamtGB"])} GB" : "–", J.Dbl(_system["ramProzent"]) / 100,
             J.Str(_system["arkRamGB"]) is { Length: > 0 } a && a != "0" ? Loc.L($"ARK uses {a} GB", $"ARK nutzt {a} GB") : null);
        Tile("", Loc.L("Servers online", "Server online"), $"{s.Count(x => x.Online)} / {s.Count}", null, string.Join(" · ", _model.GamesShown.Select(g => $"{Games.Short(g)} {s.Count(x => x.Game == g && x.Online)}")));
        Tile("", Loc.L("Players", "Spieler"), s.Sum(x => x.Players).ToString(), null,
             s.Where(x => x.Players > 0).OrderByDescending(x => x.Players).Take(2).Select(x => $"{x.Name} {x.Players}").DefaultIfEmpty(Loc.L("Nobody online", "Niemand online")).Aggregate((x, y) => x + " · " + y));
        if (J.Str(_system["netzMbit"]) is { Length: > 0 } n) Tile("", Loc.L("Network", "Netzwerk"), n + " Mbit/s", null, null);
        if (J.Date(_system["laufzeitSeit"]) is DateTime up) Tile("", Loc.L("Root running for", "Root läuft seit"), Format.Uptime(up), null, up.ToString("g", Loc.Culture));

        // what needs a look: updates waiting, servers down that should run
        _attention.Children.Clear();
        var items = new List<(string Kind, string Text, GameServer S)>();
        foreach (var x in s)
        {
            if (x.Maintenance) items.Add(("busy", Loc.L($"{x.Name} is in maintenance mode", $"{x.Name} ist im Wartungsmodus"), x));
            else if (!x.Online && x.Wanted == "an" && x.StatusKind == "off") items.Add(("error", Loc.L($"{x.Name} should be running but is off", $"{x.Name} sollte laufen, ist aber aus"), x));
            else if (x.UpdateAvailable) items.Add(("busy", x.UpdateStatus == "neustart"
                ? Loc.L($"{x.Name}: update installed, takes effect after a restart", $"{x.Name}: Update installiert, wirkt nach einem Neustart")
                : Loc.L($"{x.Name}: a game update is available", $"{x.Name}: ein Spiel-Update ist verfügbar"), x));
        }
        if (items.Count > 0)
        {
            _attention.Children.Add(Ui.Section(Loc.L("Needs attention", "Braucht Aufmerksamkeit")));
            foreach (var (kind, text, srv) in items.Take(6))
            {
                var row = new DockPanel();
                var open = Ui.Button(Loc.L("Open", "Öffnen"), () => { MainWindow.OpenServer(srv.Id); return Task.CompletedTask; });
                DockPanel.SetDock(open, Dock.Right);
                row.Children.Add(open);
                var dot = Ui.Dot(kind);
                dot.Margin = new Thickness(0, 0, 12, 0);
                row.Children.Add(dot);
                row.Children.Add(Ui.Text(text));
                _attention.Children.Add(Ui.Card(row, new Thickness(0, 0, 0, 4)));
            }
        }

        _drives.Children.Clear();
        foreach (var d in J.Objects(_system["platten"]))
        {
            var total = J.Dbl(d["gesamtGB"]) ?? 0;
            var free = J.Dbl(d["freiGB"]) ?? 0;
            var row = new DockPanel();
            var info = Ui.Caption(Loc.L($"{free:0} GB free of {total:0} GB", $"{free:0} GB frei von {total:0} GB"));
            DockPanel.SetDock(info, Dock.Right);
            row.Children.Add(info);
            row.Children.Add(Ui.Text($"{J.Str(d["lw"])}  {J.Str(d["name"])}", 14, bold: true));
            var bar = new ProgressBar { Value = total > 0 ? (total - free) / total * 100 : 0, Height = 4, Margin = new Thickness(0, 8, 0, 0) };
            if (total > 0 && free / total < 0.1) bar.Foreground = (Brush)FindResource("StatusError");
            var col = new StackPanel();
            col.Children.Add(row);
            col.Children.Add(bar);
            _drives.Children.Add(Ui.Card(col, new Thickness(0, 0, 0, 4)));
        }
        MainWindow.Current?.UpdateHeader();
    }

    private static string Pct(JsonNode? v) => J.Dbl(v) is double d ? $"{d:0} %" : "–";

    private void Tile(string glyph, string title, string value, double? fraction, string? detail)
    {
        var p = new StackPanel();
        p.Children.Add(Ui.Row(Ui.Icon(glyph, 14), new TextBlock { Text = title, Style = Ui.Res("Caption"), Margin = new Thickness(8, 0, 0, 0) }));
        p.Children.Add(new TextBlock { Text = value, FontSize = 24, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 6, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis });
        if (fraction is double f)
        {
            var bar = new ProgressBar { Value = Math.Clamp(f, 0, 1) * 100, Height = 4, Margin = new Thickness(0, 8, 0, 0) };
            if (f > 0.85) bar.Foreground = (Brush)FindResource("StatusError");
            p.Children.Add(bar);
        }
        if (!string.IsNullOrEmpty(detail)) p.Children.Add(new TextBlock { Text = detail, Style = Ui.Res("Caption"), Margin = new Thickness(0, 6, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis });
        var card = Ui.Card(p, new Thickness(0, 0, 12, 12));
        card.MinHeight = 112;
        _tiles.Children.Add(card);
    }

    private async Task LoadSystem()
    {
        if (_model.Demo) { _system = DemoSystem(); Render(); FillLoad(); return; }
        try
        {
            _system = await _model.Get("api/system");
            Render();
            FillLoad();
        }
        catch (Exception e) { _model.LastError = AppModel.Message(e); }
    }

    private void FillLoad()
    {
        var cpu = new List<(DateTime, double)>();
        var ram = new List<(DateTime, double)>();
        if (_system["verlauf"] is JsonArray rows)
            foreach (var row in rows.OfType<JsonArray>())
            {
                if (row.Count < 3 || J.Date(row[0]) is not DateTime t) continue;
                if (J.Dbl(row[1]) is double c) cpu.Add((t, c));
                if (J.Dbl(row[2]) is double r) ram.Add((t, r));
            }
        _load.Data = [new("RAM", LineChart.Palette[0], ram), new("CPU", LineChart.Palette[1], cpu)];
    }

    private async Task LoadPlayers()
    {
        if (!_model.GamesShown.Contains("ark")) return;
        try
        {
            var r = _model.Demo ? DemoHistory(_hours) : await _model.Get($"api/verlauf?stunden={_hours}");
            var sums = new SortedDictionary<DateTime, double>();
            if (r is JsonObject o)
                foreach (var (_, series) in o)
                    foreach (var row in (series as JsonArray ?? []).OfType<JsonArray>())
                    {
                        if (row.Count < 2 || J.Date(row[0]) is not DateTime t) continue;
                        // the servers are counted in the same minute; sum per time slot
                        var slot = new DateTime(t.Ticks - t.Ticks % TimeSpan.FromMinutes(_hours > 48 ? 30 : 1).Ticks);
                        sums[slot] = (sums.TryGetValue(slot, out var v) ? v : 0) + (J.Dbl(row[1]) ?? 0);
                    }
            _players.Data = [new(Loc.L("Players", "Spieler"), LineChart.Palette[0], sums.Select(k => (k.Key, k.Value)).ToList(), Fill: true)];
        }
        catch { /* the history is optional */ }
    }

    // ---------- sample data for the demo screenshots ----------

    private static JsonNode DemoSystem()
    {
        var now = DateTime.Now;
        var rnd = new Random(4);
        var v = new JsonArray();
        for (var i = 180; i >= 0; i--)
            v.Add(new JsonArray(now.AddSeconds(-i * 10).ToString("s"), 28 + 14 * Math.Sin(i / 9.0) + rnd.Next(8), 61 + rnd.Next(3)));
        return new JsonObject
        {
            ["cpu"] = 34, ["kerne"] = 32, ["ramGesamtGB"] = 127.8, ["ramBelegtGB"] = 79.4, ["ramProzent"] = 62, ["arkRamGB"] = 58.1,
            ["netzMbit"] = 18.6, ["laufzeitSeit"] = now.AddDays(-6).AddHours(-4).ToString("s"), ["verlauf"] = v,
            ["platten"] = new JsonArray(
                new JsonObject { ["lw"] = "C:", ["name"] = "System", ["gesamtGB"] = 476, ["freiGB"] = 212.4 },
                new JsonObject { ["lw"] = "D:", ["name"] = "Spieleserver", ["gesamtGB"] = 1863, ["freiGB"] = 905.1 },
                new JsonObject { ["lw"] = "F:", ["name"] = "Backup", ["gesamtGB"] = 3726, ["freiGB"] = 2210.7 }),
        };
    }

    public static JsonNode DemoHistory(int hours)
    {
        var now = DateTime.Now;
        var o = new JsonObject();
        var names = new[] { "TheIsland", "Ragnarok", "ScorchedEarth", "Dragontopia" };
        var steps = 200;
        for (var n = 0; n < names.Length; n++)
        {
            var a = new JsonArray();
            for (var i = steps; i >= 0; i--)
            {
                var t = now.AddHours(-hours * i / (double)steps);
                var evening = Math.Max(0, Math.Sin((t.Hour + t.Minute / 60.0 - 13) / 24 * 2 * Math.PI));
                a.Add(new JsonArray(t.ToString("s"), Math.Round((12 - n * 3) * evening + (n + i) % 3)));
            }
            o[names[n]] = a;
        }
        return o;
    }
}
