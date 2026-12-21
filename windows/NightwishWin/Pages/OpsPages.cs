using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using NightwishWin.Core;

namespace NightwishWin.Pages;

// Servermanager 1.10: maintenance mode and RAM restart, weekly report, player history of every game,
// and updates (the Servermanager on the server and this app).

/// <summary>Maintenance mode and RAM restart for every server (admins).</summary>
public sealed class MaintenancePage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly StackPanel _list = new();
    private readonly TextBox _window = new() { Width = 70, TextAlignment = TextAlignment.Center };

    public string Title => Loc.L("Maintenance & RAM", "Wartung & RAM");
    public string Subtitle => Loc.L("Maintenance mode and automatic RAM restart per server", "Wartungsmodus und automatischer RAM-Neustart pro Server");
    public FrameworkElement? Toolbar => null;

    public MaintenancePage()
    {
        Content = Ui.Scroll(_list);
        Loaded += async (_, _) => await Load();
    }

    public void ServersChanged() { }
    public void Leave() { }

    private async Task Load()
    {
        _list.Children.Clear();
        _list.Children.Add(Ui.Caption(Loc.L("Maintenance mode: players get a message in the game and the status page shows \"Maintenance\". While it is on, crash restart, hang detection and RAM restart pause.",
                                            "Wartungsmodus: Die Spieler bekommen eine Nachricht im Spiel, die Statusseite zeigt „Wartung“. Solange er an ist, pausieren Absturz-Neustart, Hänger-Erkennung und RAM-Neustart."), wrap: true));
        _list.Children.Add(new Border { Height = 6 });
        _list.Children.Add(Ui.Caption(Loc.L("RAM restart: if a server uses more memory than its limit, it is restarted. Nobody online: right away. With players: only in the night window, with a 15-minute warning. At most every 6 hours, 0 = off.",
                                            "RAM-Neustart: Braucht ein Server mehr Arbeitsspeicher als die Grenze, wird er neu gestartet. Niemand online: sofort. Mit Spielern: nur im Zeitfenster nachts, mit 15 Minuten Vorwarnung. Höchstens alle 6 Stunden, 0 = aus."), wrap: true));
        _list.Children.Add(new Border { Height = 10 });
        if (_model.Demo) return;
        try
        {
            var r = await _model.Get("api/pflege");
            _window.Text = J.Str(r["fenster"]) is { Length: > 0 } f ? f : "04-06";
            _list.Children.Add(Ui.SettingRow(Loc.L("Time window for restarts with players", "Zeitfenster für Neustarts mit Spielern"), Loc.L("Hours from-to, e.g. 04-06", "Stunden von-bis, z. B. 04-06"),
                Ui.Row(_window, Ui.Button("OK", () => Post(new() { ["fenster"] = _window.Text.Trim() }))), ""));
            var all = J.Objects(r["server"]);
            foreach (var g in Games.Order)
            {
                var list = all.Where(s => J.Str(s["spiel"]) == g).ToList();
                if (list.Count == 0) continue;
                _list.Children.Add(Ui.Section(Games.Title(g)));
                foreach (var s in list) _list.Children.Add(Row(s));
            }
        }
        catch (Exception e) { _list.Children.Add(Ui.Text(AppModel.Message(e), wrap: true)); }
    }

    private UIElement Row(JsonObject s)
    {
        var key = J.Str(s["key"]);
        var on = J.Bool(s["wartung"]);
        var g = new Grid();
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var left = new StackPanel();
        left.Children.Add(Ui.Row(Ui.Dot(on ? "busy" : J.Bool(s["online"]) ? "ok" : "off", 9), new TextBlock { Text = J.Str(s["name"]), FontWeight = FontWeights.SemiBold, Margin = new Thickness(10, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center }));
        var info = new List<string>();
        if (J.Dbl(s["ramGB"]) is double ram) info.Add(Loc.L($"RAM now {ram:0.#} GB", $"RAM jetzt {ram:0.#} GB"));
        if (on) info.Add(Loc.L("Maintenance since ", "Wartung seit ") + (J.Date(s["wartungSeit"])?.ToString("g", Loc.Culture) ?? "") + (J.Str(s["wartungVon"]) is { Length: > 0 } v ? " · " + v : ""));
        if (info.Count > 0) left.Children.Add(Ui.Caption(string.Join(" · ", info)));
        g.Children.Add(left);
        var ram0 = J.Dbl(s["ramGrenze"]) ?? 0;
        var box = new TextBox { Width = 60, Text = ram0 > 0 ? ram0.ToString("0.#", Loc.Culture) : "0", TextAlignment = TextAlignment.Right };
        var right = Ui.Row(Ui.Caption(Loc.L("RAM restart from ", "RAM-Neustart ab ")), box, Ui.Caption(" GB"),
            Ui.Button("OK", () => Post(new() { ["key"] = key, ["ramGB"] = double.TryParse(box.Text.Replace(',', '.'), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var d) ? d : 0 })),
            on ? Ui.Button(Loc.L("End maintenance", "Wartung beenden"), () => Post(new() { ["key"] = key, ["wartung"] = false }), "")
               : Ui.Button(Loc.L("Maintenance …", "Wartung …"), () =>
               {
                   var text = TextDialog.Ask(Loc.L($"Maintenance mode for {J.Str(s["name"])}", $"Wartungsmodus für {J.Str(s["name"])}"),
                                             Loc.L("Message to the players (empty = default text)", "Nachricht an die Spieler (leer = Standardtext)"));
                   return text is null ? Task.CompletedTask : Post(new() { ["key"] = key, ["wartung"] = true, ["text"] = text });
               }, ""));
        Grid.SetColumn(right, 1);
        g.Children.Add(right);
        return Ui.Card(g, new Thickness(0, 0, 0, 4));
    }

    private async Task Post(Dictionary<string, object?> body)
    {
        Ui.Message(await _model.Send("api/pflege", body));
        await Load();
        await _model.Refresh();
    }
}

/// <summary>API keys for other apps and scripts (every user; admins see all keys). Servermanager 1.12.</summary>
public sealed class ApiKeysPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly StackPanel _list = new();
    private readonly TextBox _name = new() { Width = 220 };
    private readonly CheckBox _readOnly = new() { Content = Loc.L("read only", "nur lesen"), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(10, 0, 10, 0) };
    private string? _newKey;
    private string _newName = "";

    public string Title => Loc.L("API keys", "API-Schlüssel");
    public string Subtitle => Loc.L("Let other apps, scripts or Home Assistant use the Servermanager", "Andere Apps, Skripte oder Home Assistant mit dem Servermanager verbinden");
    public FrameworkElement? Toolbar => null;

    public ApiKeysPage()
    {
        Content = Ui.Scroll(_list);
        Loaded += async (_, _) => await Load();
    }

    public void ServersChanged() { }
    public void Leave() { _newKey = null; }

    private async Task Load()
    {
        _list.Children.Clear();
        _list.Children.Add(Ui.Caption(Loc.L("A key has exactly your permissions, or read only. Send it with every request as the header \"Authorization: Bearer nwk_…\". All endpoints are described in API.md on GitHub.",
                                            "Ein Schlüssel hat genau deine Rechte, auf Wunsch nur zum Lesen. Schick ihn mit jeder Anfrage als Kopfzeile „Authorization: Bearer nwk_…“. Alle Befehle stehen in API.md auf GitHub."), wrap: true));
        _list.Children.Add(Ui.Row(Ui.Button(Loc.L("Open guide", "Anleitung öffnen"), () => { Process.Start(new ProcessStartInfo("https://github.com/lucal2211/Nightwish-Servermanager/blob/main/API.md") { UseShellExecute = true }); return Task.CompletedTask; }, "")));
        _list.Children.Add(new Border { Height = 10 });
        if (_newKey is not null)
        {
            var box = Ui.Mono(); box.Text = _newKey; box.Height = double.NaN; box.MinHeight = 0;
            var p = new StackPanel();
            p.Children.Add(Ui.Text(Loc.L($"New key \"{_newName}\"", $"Neuer Schlüssel „{_newName}“"), bold: true));
            p.Children.Add(Ui.Caption(Loc.L("Copy it now. It is shown only this once.", "Jetzt kopieren. Er wird nur dieses eine Mal angezeigt.")));
            p.Children.Add(new Border { Height = 6 });
            p.Children.Add(box);
            p.Children.Add(new Border { Height = 6 });
            var key = _newKey;
            p.Children.Add(Ui.Row(Ui.Button(Loc.L("Copy", "Kopieren"), () => { Clipboard.SetText(key); Ui.Message(Loc.L("Key copied", "Schlüssel kopiert")); return Task.CompletedTask; }, "", accent: true)));
            _list.Children.Add(Ui.Card(p, new Thickness(0, 0, 0, 10)));
        }
        _list.Children.Add(Ui.SettingRow(Loc.L("New key", "Neuer Schlüssel"), Loc.L("Name, e.g. Home Assistant", "Name, z. B. Home Assistant"),
            Ui.Row(_name, _readOnly, Ui.Button(Loc.L("Create", "Erstellen"), Create, "", accent: true)), ""));
        if (_model.Demo) return;
        try
        {
            var r = await _model.Get("api/apischluessel");
            var admin = J.Bool(r["admin"]);
            var keys = J.Objects(r["liste"]);
            _list.Children.Add(Ui.Section(Loc.L("Keys", "Schlüssel")));
            if (keys.Count == 0) _list.Children.Add(Ui.Caption(Loc.L("No API keys yet.", "Noch keine API-Schlüssel.")));
            foreach (var k in keys)
            {
                var g = new Grid();
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var left = new StackPanel();
                left.Children.Add(Ui.Text(J.Str(k["name"]) + "   " + J.Str(k["anfang"]) + "…", bold: true));
                var info = new List<string>();
                if (admin) info.Add(Loc.L("user ", "Benutzer ") + J.Str(k["benutzer"]));
                info.Add(J.Bool(k["nurLesen"]) ? Loc.L("read only", "nur lesen") : Loc.L("same permissions as the user", "Rechte wie der Benutzer"));
                info.Add(Loc.L("created ", "erstellt ") + (J.Date(k["erstellt"])?.ToString("g", Loc.Culture) ?? ""));
                info.Add(J.Date(k["zuletzt"]) is DateTime z ? Loc.L("last used ", "zuletzt benutzt ") + z.ToString("g", Loc.Culture) + (J.Str(k["zuletztIp"]) is { Length: > 0 } ip ? " · " + ip : "") : Loc.L("never used", "noch nie benutzt"));
                left.Children.Add(Ui.Caption(string.Join(" · ", info), wrap: true));
                g.Children.Add(left);
                var id = J.Str(k["id"]); var name = J.Str(k["name"]);
                var del = Ui.Button(Loc.L("Delete", "Löschen"), async () =>
                {
                    if (!Ui.Confirm(Loc.L($"Delete the API key \"{name}\"? Apps that use it lose access.", $"API-Schlüssel „{name}“ löschen? Apps, die ihn benutzen, haben danach keinen Zugriff mehr."))) return;
                    Ui.Message(await _model.Send("api/apischluessel", new() { ["aktion"] = "loeschen", ["id"] = id }));
                    await Load();
                }, "");
                Grid.SetColumn(del, 1);
                g.Children.Add(del);
                _list.Children.Add(Ui.Card(g, new Thickness(0, 0, 0, 4)));
            }
        }
        catch (Exception e) { _list.Children.Add(Ui.Text(AppModel.Message(e), wrap: true)); }
    }

    private async Task Create()
    {
        var name = _name.Text.Trim();
        if (name.Length == 0) { Ui.Message(Loc.L("Please enter a name.", "Bitte einen Namen angeben.")); return; }
        try
        {
            var r = await _model.Post("api/apischluessel", new() { ["aktion"] = "neu", ["name"] = name, ["nurLesen"] = _readOnly.IsChecked == true });
            _newKey = J.Str(r["schluessel"]); _newName = name; _name.Text = ""; _readOnly.IsChecked = false;
        }
        catch (Exception e) { Ui.Message(AppModel.Message(e)); }
        await Load();
    }
}

/// <summary>The weekly report (admins): can be switched on and off; shows the last 7 days of all servers.</summary>
public sealed class WeeklyReportPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly StackPanel _list = new();
    private string _chosen = "";

    public string Title => Loc.L("Weekly report", "Wochenbericht");
    public string Subtitle => Loc.L("The last 7 days of all servers", "Die letzten 7 Tage aller Server");
    public FrameworkElement? Toolbar => null;

    private static readonly string[] Days = [Loc.L("Sunday", "Sonntag"), Loc.L("Monday", "Montag"), Loc.L("Tuesday", "Dienstag"), Loc.L("Wednesday", "Mittwoch"),
                                             Loc.L("Thursday", "Donnerstag"), Loc.L("Friday", "Freitag"), Loc.L("Saturday", "Samstag")];

    public WeeklyReportPage()
    {
        Content = Ui.Scroll(_list);
        Loaded += async (_, _) => await Load();
    }

    public void ServersChanged() { }
    public void Leave() { }

    private async Task Load()
    {
        _list.Children.Clear();
        if (_model.Demo) return;
        try
        {
            var r = await _model.Get("api/wochenbericht" + (_chosen.Length > 0 ? "?datum=" + J.Q(_chosen) : ""));
            var c = r["konfig"] as JsonObject ?? [];
            var on = J.Bool(c["an"]);
            var discordOk = J.Bool(r["discordMoeglich"]);
            var sw = new CheckBox { IsChecked = on, Content = on ? Loc.L("On", "An") : Loc.L("Off", "Aus"), MinWidth = 70 };
            sw.Click += async (_, _) => await Post(new() { ["an"] = sw.IsChecked == true });
            _list.Children.Add(Ui.SettingRow(Loc.L("Weekly report", "Wochenbericht"),
                Loc.L("Sums up player hours, peaks, crashes, hangs and updates. When it is off, nothing is created or sent.", "Fasst Spielerstunden, Höchststände, Abstürze, Hänger und Updates zusammen. Ausgeschaltet wird nichts erstellt und nichts gesendet."), sw, ""));
            if (!on) return;

            var day = new ComboBox { Width = 140 };
            foreach (var d in Days) day.Items.Add(d);
            day.SelectedIndex = Math.Clamp(J.Int(c["tag"]) ?? 1, 0, 6);
            var time = new TextBox { Width = 60, Text = J.Str(c["zeit"]) is { Length: > 0 } z ? z : "09:00", TextAlignment = TextAlignment.Center };
            var discord = new CheckBox { Content = "Discord", IsChecked = J.Bool(c["discord"]), IsEnabled = discordOk, Margin = new Thickness(12, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            _list.Children.Add(Ui.SettingRow(Loc.L("Create automatically", "Automatisch erstellen"),
                discordOk ? null : Loc.L("Discord needs Pro and a Discord webhook.", "Discord braucht Pro und einen Discord-Webhook."),
                Ui.Row(day, new TextBlock { Text = Loc.L("  at  ", "  um  "), VerticalAlignment = VerticalAlignment.Center }, time, discord,
                       Ui.Button(Loc.L("Save", "Speichern"), () => Post(new() { ["tag"] = day.SelectedIndex, ["zeit"] = time.Text.Trim(), ["discord"] = discord.IsChecked == true })),
                       Ui.Button(Loc.L("Create now", "Jetzt erstellen"), () => Post(new() { ["aktion"] = "jetzt" }))), ""));

            var saved = J.Strings(r["gespeichert"]);
            if (saved.Count > 0)
            {
                var pick = new ComboBox { Width = 200 };
                pick.Items.Add(new ComboBoxItem { Content = Loc.L("Last 7 days", "Letzte 7 Tage"), Tag = "" });
                foreach (var s in saved) pick.Items.Add(new ComboBoxItem { Content = Loc.L("Report of ", "Bericht vom ") + s, Tag = s, IsSelected = s == _chosen });
                if (_chosen.Length == 0) pick.SelectedIndex = 0;
                pick.SelectionChanged += async (_, _) => { _chosen = (string)((ComboBoxItem)pick.SelectedItem).Tag; await Load(); };
                _list.Children.Add(Ui.SettingRow(Loc.L("Saved reports", "Gespeicherte Berichte"), null, pick, ""));
            }
            if (r["bericht"] is JsonObject b) Report(b);
        }
        catch (Exception e) { _list.Children.Add(Ui.Text(AppModel.Message(e), wrap: true)); }
    }

    private void Report(JsonObject b)
    {
        var g = b["gesamt"] as JsonObject ?? [];
        _list.Children.Add(Ui.Section(Loc.L("Period: ", "Zeitraum: ") + $"{J.Date(b["von"])?.ToString("g", Loc.Culture)} – {J.Date(b["bis"])?.ToString("g", Loc.Culture)}"));
        var tiles = new System.Windows.Controls.Primitives.UniformGrid { Columns = 4 };
        void Tile(string value, string label, bool warn = false)
        {
            var p = new StackPanel();
            p.Children.Add(new TextBlock { Text = value, FontSize = 24, FontWeight = FontWeights.SemiBold, Foreground = warn ? MainWindow.StatusBrush("error") : (Brush)FindResource("TextFillColorPrimaryBrush") });
            p.Children.Add(Ui.Caption(label, wrap: true));
            tiles.Children.Add(Ui.Card(p, new Thickness(0, 0, 8, 8)));
        }
        Tile(J.Str(g["spielerStunden"]), Loc.L("Player hours", "Spielerstunden"));
        Tile(J.Str(g["spitze"]), Loc.L("Peak at the same time", "Höchststand gleichzeitig"));
        Tile(Loc.L($"{J.Str(g["besteStunde"])}:00", $"{J.Str(g["besteStunde"])} Uhr"), Loc.L("Most players on average", "Meiste Spieler im Schnitt"));
        Tile(J.Str(g["arkSpieler"]) + ((J.Int(g["arkNeu"]) ?? 0) > 0 ? Loc.L($" ({J.Str(g["arkNeu"])} new)", $" ({J.Str(g["arkNeu"])} neu)") : ""), Loc.L("ARK players this week", "ARK-Spieler in der Woche"));
        Tile(J.Str(g["abstuerze"]), Loc.L("Crashes / autostarts", "Abstürze / Autostarts"), (J.Int(g["abstuerze"]) ?? 0) > 0);
        Tile(J.Str(g["haenger"]), Loc.L("Hangs", "Hänger"), (J.Int(g["haenger"]) ?? 0) > 0);
        Tile(J.Str(g["updates"]), "Updates");
        _list.Children.Add(tiles);

        var hours = (b["stunden"] as JsonArray ?? []).Select(n => J.Dbl(n) ?? 0).ToList();
        if (hours.Any(h => h > 0))
        {
            _list.Children.Add(Ui.Section(Loc.L("Players by time of day (average of all servers)", "Spieler im Tagesverlauf (Durchschnitt aller Server)")));
            var bars = new Grid { Height = 140 };
            var max = Math.Max(1, hours.Max());
            for (var h = 0; h < hours.Count; h++)
            {
                bars.ColumnDefinitions.Add(new ColumnDefinition());
                var col = new DockPanel { Margin = new Thickness(2, 0, 2, 0), ToolTip = $"{h}:00 · Ø {hours[h]:0.#}" };
                var lbl = Ui.Caption(h % 3 == 0 ? h.ToString("00") : "");
                lbl.HorizontalAlignment = HorizontalAlignment.Center;
                DockPanel.SetDock(lbl, Dock.Bottom);
                col.Children.Add(lbl);
                col.Children.Add(new Border { Height = Math.Max(2, 110 * hours[h] / max), VerticalAlignment = VerticalAlignment.Bottom, Background = new SolidColorBrush(LineChart.Palette[1]), CornerRadius = new CornerRadius(2) });
                Grid.SetColumn(col, h);
                bars.Children.Add(col);
            }
            _list.Children.Add(Ui.Card(bars));
        }

        _list.Children.Add(Ui.Section(Loc.L("Servers", "Server")));
        var grid = new DataGrid { AutoGenerateColumns = false, IsReadOnly = true, HeadersVisibility = DataGridHeadersVisibility.Column, GridLinesVisibility = DataGridGridLinesVisibility.None, BorderThickness = new Thickness(0), Background = Brushes.Transparent, MaxHeight = 420 };
        void Col(string h, string path, double w) => grid.Columns.Add(new DataGridTextColumn { Header = h, Binding = new System.Windows.Data.Binding(path), Width = w > 0 ? new DataGridLength(w) : new DataGridLength(1, DataGridLengthUnitType.Star) });
        Col(Loc.L("Server", "Server"), nameof(Line.Name), 0);
        Col(Loc.L("Game", "Spiel"), nameof(Line.Game), 150);
        Col(Loc.L("Player h", "Spieler-h"), nameof(Line.Hours), 90);
        Col(Loc.L("Peak", "Höchststand"), nameof(Line.Peak), 90);
        Col("Ø", nameof(Line.Avg), 60);
        Col(Loc.L("Online h", "Online-h"), nameof(Line.Online), 80);
        Col(Loc.L("Crashes", "Abstürze"), nameof(Line.Crashes), 80);
        Col(Loc.L("Hangs", "Hänger"), nameof(Line.Hangs), 70);
        Col("Updates", nameof(Line.Updates), 70);
        grid.ItemsSource = J.Objects(b["server"]).Select(s => new Line(J.Str(s["name"]), Games.Short(J.Str(s["spiel"])), J.Str(s["spielerStunden"]), J.Str(s["spitze"]), J.Str(s["schnitt"]),
                                                                       J.Str(s["onlineStunden"]), J.Str(s["abstuerze"]), J.Str(s["haenger"]), J.Str(s["updates"]))).ToList();
        _list.Children.Add(Ui.Card(grid));

        var events = J.Objects(b["ereignisse"]);
        if (events.Count > 0)
        {
            _list.Children.Add(Ui.Section(Loc.L("Events", "Ereignisse")));
            var ev = new StackPanel();
            foreach (var e in Enumerable.Reverse(events))
                ev.Children.Add(Ui.Caption($"{J.Date(e["zeit"])?.ToString("g", Loc.Culture)}  ·  {J.Str(e["text"])}", wrap: true));
            _list.Children.Add(Ui.Card(ev));
        }
    }

    public sealed record Line(string Name, string Game, string Hours, string Peak, string Avg, string Online, string Crashes, string Hangs, string Updates);

    private async Task Post(Dictionary<string, object?> body)
    {
        Ui.Message(await _model.Send("api/wochenbericht", body));
        await Load();
    }
}

/// <summary>Server tab "History" for the other games: player count over time and the previous players.</summary>
public sealed class GameHistoryPanel : UserControl
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly GameServer _s;
    private readonly LineChart _chart = new() { Height = 260 };
    private readonly ComboBox _period = new() { Width = 130 };
    private readonly TextBlock _peak = new() { Style = Ui.Res("Caption"), Margin = new Thickness(12, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
    private readonly StackPanel _known = new();

    public GameHistoryPanel(GameServer s)
    {
        _s = s;
        foreach (var (h, t) in new[] { (6, Loc.L("6 hours", "6 Stunden")), (24, "24 h"), (72, Loc.L("3 days", "3 Tage")), (168, Loc.L("7 days", "7 Tage")), (720, Loc.L("30 days", "30 Tage")) })
            _period.Items.Add(new ComboBoxItem { Content = t, Tag = h });
        _period.SelectedIndex = 1;
        _period.SelectionChanged += async (_, _) => await Load();
        var p = new StackPanel { Margin = new Thickness(0, 8, 0, 0) };
        p.Children.Add(Ui.Row(_period, _peak));
        p.Children.Add(Ui.Card(_chart, new Thickness(0, 10, 0, 8)));
        p.Children.Add(_known);
        Content = Ui.Scroll(p);
        Loaded += async (_, _) => await Load();
    }

    private async Task Load()
    {
        if (_model.Demo) return;
        var hours = (int)((ComboBoxItem)_period.SelectedItem).Tag;
        try
        {
            var r = await _model.Get($"api/spiel/verlauf?id={J.Q(_s.Key)}&stunden={hours}");
            var pts = (r["punkte"] as JsonArray ?? []).OfType<JsonArray>().Where(a => a.Count >= 2 && J.Date(a[0]) is not null)
                                                       .Select(a => (J.Date(a[0])!.Value, J.Dbl(a[1]) ?? 0)).ToList();
            _chart.Data = [new LineChart.Series(_s.Name, LineChart.Palette[1], pts, Fill: true)];
            _peak.Text = pts.Count > 0 ? Loc.L($"Peak: {pts.Max(x => x.Item2):0} players", $"Höchststand: {pts.Max(x => x.Item2):0} Spieler")
                                       : Loc.L("No data yet. The Servermanager records the player count every minute (from version 1.10).", "Noch keine Daten. Der Servermanager zeichnet die Spielerzahl jede Minute auf (ab Version 1.10).");
        }
        catch (Exception e) { _peak.Text = AppModel.Message(e); }

        _known.Children.Clear();
        if (!_model.Permissions.CanSeePlayers(_s.Game)) return;
        try
        {
            var list = J.Objects((await _model.Get($"api/spiel/bekannte?id={J.Q(_s.Key)}"))["liste"]);
            _known.Children.Add(Ui.Section(Loc.L($"Previous players ({list.Count})", $"Bisherige Spieler ({list.Count})")));
            if (list.Count == 0)
                _known.Children.Add(Ui.Caption(_s.Game is "valheim" or "enshrouded" or "satisfactory" or "vrising"
                    ? Loc.L("This game only reports the number of players, no names.", "Dieses Spiel meldet nur die Anzahl der Spieler, keine Namen.")
                    : Loc.L("Nobody recorded yet.", "Noch niemand aufgezeichnet."), wrap: true));
            foreach (var x in list)
            {
                var row = new DockPanel();
                var h = Ui.Caption($"{J.Str(x["stunden"])} h");
                DockPanel.SetDock(h, Dock.Right);
                row.Children.Add(h);
                var l = new StackPanel();
                l.Children.Add(Ui.Text(J.Str(x["name"]), 14, bold: true));
                l.Children.Add(Ui.Caption(Loc.L("last seen ", "zuletzt ") + J.Date(x["zuletzt"])?.ToString("g", Loc.Culture) + Loc.L(" · first ", " · erstmals ") + J.Date(x["erst"])?.ToString("g", Loc.Culture)));
                row.Children.Add(l);
                _known.Children.Add(Ui.Card(row, new Thickness(0, 0, 0, 4)));
            }
        }
        catch { /* older Servermanager: no list */ }
    }
}

/// <summary>Newest app release on GitHub, checked once at start and on the updates page.</summary>
public static class AppUpdate
{
    public const string SetupUrl = "https://github.com/lucal2211/Nightwish-Servermanager/releases/latest/download/NightwishServermanager-WindowsApp-Setup.exe";
    public static string? Latest { get; private set; }
    public static string? Page { get; private set; }
    public static bool Available => Latest is not null && IsNewer(Latest, AppInfo.Version);
    public static event Action? Changed;

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(20) };

    static AppUpdate() => Http.DefaultRequestHeaders.UserAgent.ParseAdd("NightwishServermanager-Windows/" + AppInfo.Version);

    public static async Task Check()
    {
        try
        {
            var r = JsonNode.Parse(await Http.GetStringAsync("https://api.github.com/repos/lucal2211/Nightwish-Servermanager/releases/latest"));
            var tag = J.Str(r?["tag_name"]);
            Latest = tag.StartsWith('v') ? tag[1..] : tag;
            Page = J.Str(r?["html_url"]);
            Changed?.Invoke();
        }
        catch { /* offline or GitHub limit: try again later */ }
    }

    public static bool IsNewer(string a, string b)
    {
        var x = a.Split('.').Select(p => int.TryParse(p, out var n) ? n : 0).ToArray();
        var y = b.Split('.').Select(p => int.TryParse(p, out var n) ? n : 0).ToArray();
        for (var i = 0; i < Math.Max(x.Length, y.Length); i++)
        {
            var p = i < x.Length ? x[i] : 0; var q = i < y.Length ? y[i] : 0;
            if (p != q) return p > q;
        }
        return false;
    }

    /// <summary>Downloads the setup, runs it silently (it closes this app and opens the new version) and quits.</summary>
    public static async Task Install(Action<string> progress)
    {
        var file = Path.Combine(Path.GetTempPath(), "NightwishServermanager-WindowsApp-Setup.exe");
        progress(Loc.L("Downloading …", "Wird heruntergeladen …"));
        using (var resp = await Http.GetAsync(SetupUrl, HttpCompletionOption.ResponseHeadersRead))
        {
            resp.EnsureSuccessStatusCode();
            await using var src = await resp.Content.ReadAsStreamAsync();
            await using var dst = File.Create(file);
            await src.CopyToAsync(dst);
        }
        progress(Loc.L("Installing …", "Wird installiert …"));
        Process.Start(new ProcessStartInfo(file, "/SILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS") { UseShellExecute = true });
        ((App)Application.Current).Quit();
    }
}

/// <summary>Updates: the Servermanager on the server (admins) and this app.</summary>
public sealed class UpdatesPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly StackPanel _list = new();
    private bool _waiting;

    public string Title => Loc.L("Updates", "Updates");
    public string Subtitle => Loc.L("Servermanager and app", "Servermanager und App");
    public FrameworkElement? Toolbar => null;

    public UpdatesPage()
    {
        Content = Ui.Scroll(_list);
        Loaded += async (_, _) => { Render(null, null); await Load(false); };
    }

    public void ServersChanged() { }
    public void Leave() { }

    private async Task Load(bool fresh)
    {
        JsonObject? info = null, status = null;
        if (_model.Permissions.IsAdmin && !_model.Demo)
        {
            try
            {
                var r = await _model.Get("api/managerupdate" + (fresh ? "?neu=1" : ""));
                info = r["info"] as JsonObject;
                status = r["status"] as JsonObject;
            }
            catch (Exception e) { info = new JsonObject { ["fehler"] = AppModel.Message(e) }; }
        }
        await AppUpdate.Check();
        Render(info, status);
    }

    private void Render(JsonObject? info, JsonObject? status)
    {
        _list.Children.Clear();
        _list.Children.Add(Ui.Section(Loc.L("This app", "Diese App")));
        var appText = AppUpdate.Latest is null ? Loc.L($"Version {AppInfo.Version} · checking …", $"Version {AppInfo.Version} · wird geprüft …")
                    : AppUpdate.Available ? Loc.L($"Version {AppInfo.Version} · new: {AppUpdate.Latest}", $"Version {AppInfo.Version} · neu: {AppUpdate.Latest}")
                    : Loc.L($"Version {AppInfo.Version} · up to date", $"Version {AppInfo.Version} · aktuell");
        var status1 = new TextBlock { Style = Ui.Res("Caption"), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };
        UIElement appButton = AppUpdate.Available
            ? Ui.Row(status1, Ui.Button(Loc.L("Install update", "Update installieren"), async () =>
            {
                if (!Ui.Confirm(Loc.L("The app closes, installs the new version and opens again.", "Die App schließt sich, installiert die neue Version und öffnet sich wieder."))) return;
                await AppUpdate.Install(t => status1.Text = t);
            }, "", accent: true))
            : Ui.Button(Loc.L("Check now", "Jetzt prüfen"), () => Load(true), "");
        _list.Children.Add(Ui.SettingRow("Nightwish Servermanager " + Loc.L("for Windows", "für Windows"), appText, appButton, ""));

        if (!_model.Permissions.IsAdmin) return;
        _list.Children.Add(Ui.Section("Servermanager"));
        if (info is null) { _list.Children.Add(Ui.Caption(Loc.L("Loading …", "Wird geladen …"))); return; }
        var current = J.Str(info["aktuell"]);
        var text = J.Str(info["fehler"]) is { Length: > 0 } err ? Loc.L("Check failed: ", "Prüfung fehlgeschlagen: ") + err
                 : J.Bool(info["verfuegbar"]) ? Loc.L($"Installed {current} · new: {J.Str(info["neueste"])}", $"Installiert {current} · neu: {J.Str(info["neueste"])}")
                 : Loc.L($"Installed {current} · up to date", $"Installiert {current} · aktuell");
        var phase = J.Str(status?["phase"]);
        if (_waiting || phase is "laden" or "installieren") text += "\n" + (J.Str(status?["meldung"]) is { Length: > 0 } m ? m : Loc.L("Updating …", "Wird aktualisiert …"));
        else if (phase == "fehler") text += "\n" + Loc.L("Last update failed: ", "Letztes Update fehlgeschlagen: ") + J.Str(status?["meldung"]);
        if (J.Bool(info["verfuegbar"]) && !J.Bool(info["installierbar"]) && J.Str(info["edition"]) == "pro")
            text += "\n" + Loc.L("The Pro setup is not on GitHub. Download it via your purchase link.", "Das Pro-Setup gibt es nicht auf GitHub. Lade es über deinen Kauf-Link.");
        UIElement button = J.Bool(info["installierbar"]) && !_waiting
            ? Ui.Button(Loc.L($"Update to {J.Str(info["neueste"])}", $"Auf {J.Str(info["neueste"])} aktualisieren"), () => InstallManager(current), "", accent: true)
            : Ui.Button(Loc.L("Check now", "Jetzt prüfen"), () => Load(true), "");
        _list.Children.Add(Ui.SettingRow(Loc.L("Servermanager on the server", "Servermanager auf dem Server"), text, button, ""));
        _list.Children.Add(Ui.Caption(Loc.L("Settings, users and data stay. Running game servers keep running; the Servermanager is not reachable for a minute or two.",
                                            "Einstellungen, Benutzer und Daten bleiben erhalten. Laufende Spielserver laufen weiter, der Servermanager ist ein bis zwei Minuten nicht erreichbar."), wrap: true));
    }

    private async Task InstallManager(string old)
    {
        if (!Ui.Confirm(Loc.L("Update the Servermanager now? It is not reachable for a minute or two. Game servers keep running, but a game server update that is running is stopped.",
                              "Servermanager jetzt aktualisieren? Er ist ein bis zwei Minuten nicht erreichbar. Spielserver laufen weiter, ein gerade laufendes Spielserver-Update wird aber abgebrochen."))) return;
        Ui.Message(await _model.Send("api/managerupdate", new() { ["aktion"] = "installieren" }));
        _waiting = true;
        await Load(false);
        for (var i = 0; i < 60; i++)
        {
            await Task.Delay(5000);
            try
            {
                var r = await _model.Get("api/managerupdate");
                var now = J.Str(r["info"]?["aktuell"]);
                if (now.Length > 0 && now != old) { _waiting = false; Ui.Message(Loc.L($"Updated to {now}", $"Aktualisiert auf {now}")); break; }
                if (J.Str(r["status"]?["phase"]) == "fehler") break;
            }
            catch { /* restarting */ }
        }
        _waiting = false;
        await Load(false);
        await _model.Refresh();
    }
}

/// <summary>Asks for one line of text. Null: cancelled.</summary>
public sealed class TextDialog : Window
{
    private readonly TextBox _box = new();

    private TextDialog(string title, string label)
    {
        Title = title;
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        var p = new StackPanel { Margin = new Thickness(24), Width = 380 };
        p.Children.Add(Ui.Text(title, 15, bold: true, wrap: true));
        p.Children.Add(new TextBlock { Text = label, Margin = new Thickness(0, 14, 0, 4), TextWrapping = TextWrapping.Wrap });
        p.Children.Add(_box);
        var ok = new Button { Content = "OK", IsDefault = true, Padding = new Thickness(18, 6, 18, 6), Margin = new Thickness(0, 0, 8, 0) };
        if (Application.Current.TryFindResource("AccentButtonStyle") is Style s) ok.Style = s;
        ok.Click += (_, _) => DialogResult = true;
        var cancel = new Button { Content = Loc.L("Cancel", "Abbrechen"), IsCancel = true, Padding = new Thickness(18, 6, 18, 6) };
        p.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 16, 0, 0), Children = { ok, cancel } });
        Content = p;
        Loaded += (_, _) => _box.Focus();
    }

    public static string? Ask(string title, string label)
    {
        var d = new TextDialog(title, label) { Owner = MainWindow.Current };
        return d.ShowDialog() == true ? d._box.Text.Trim() : null;
    }
}
