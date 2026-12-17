using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>Players per ARK server over time, with a line per server that can be switched on and off.</summary>
public sealed class HistoryPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly LineChart _chart = new() { MinHeight = 320 };
    private readonly WrapPanel _legend = new() { Margin = new Thickness(0, 12, 0, 0) };
    private readonly StackPanel _toolbar = new() { Orientation = Orientation.Horizontal };
    private readonly ComboBox _period = new() { Width = 130 };
    private readonly HashSet<string> _hidden = [];
    private readonly TextBlock _peak = new() { Style = Ui.Res("Caption"), Margin = new Thickness(0, 0, 0, 10) };
    private JsonObject _data = [];

    public string Title => Loc.L("Player history", "Spieler-Verlauf");
    public string Subtitle => Loc.L("Players on the ARK servers over time", "Spieler auf den ARK-Servern im Zeitverlauf");
    public FrameworkElement? Toolbar => _toolbar;

    public HistoryPage()
    {
        foreach (var (h, t) in new[] { (24, "24 h"), (24 * 7, Loc.L("7 days", "7 Tage")), (24 * 30, Loc.L("30 days", "30 Tage")), (24 * 90, Loc.L("90 days", "90 Tage")) })
            _period.Items.Add(new ComboBoxItem { Content = t, Tag = h });
        _period.SelectedIndex = 0;
        _period.SelectionChanged += async (_, _) => await Load();
        _toolbar.Children.Add(_period);
        var p = new DockPanel();
        DockPanel.SetDock(_peak, Dock.Top);
        p.Children.Add(_peak);
        DockPanel.SetDock(_legend, Dock.Bottom);
        p.Children.Add(_legend);
        p.Children.Add(Ui.Card(_chart));
        Content = p;
        Loaded += async (_, _) => await Load();
    }

    public void ServersChanged() { }
    public void Leave() { }

    private async Task Load()
    {
        var hours = (int)((ComboBoxItem)_period.SelectedItem).Tag;
        try
        {
            _data = (_model.Demo ? DashboardPage.DemoHistory(hours) : await _model.Get($"api/verlauf?stunden={hours}")) as JsonObject ?? [];
            Draw();
        }
        catch (Exception e) { _peak.Text = AppModel.Message(e); }
    }

    private void Draw()
    {
        var series = new List<LineChart.Series>();
        _legend.Children.Clear();
        var i = 0;
        var peak = (Name: "", Value: 0.0, Time: DateTime.MinValue);
        foreach (var (name, rows) in _data.OrderBy(k => k.Key))
        {
            var color = LineChart.Palette[i++ % LineChart.Palette.Length];
            var pts = (rows as JsonArray ?? []).OfType<JsonArray>().Where(r => r.Count >= 2 && J.Date(r[0]) is not null)
                                               .Select(r => (J.Date(r[0])!.Value, J.Dbl(r[1]) ?? 0)).ToList();
            foreach (var (t, v) in pts) if (v > peak.Value) peak = (name, v, t);
            var cb = new CheckBox { IsChecked = !_hidden.Contains(name), Margin = new Thickness(0, 0, 18, 6) };
            cb.Content = Ui.Row(new System.Windows.Shapes.Rectangle { Width = 12, Height = 4, Fill = new SolidColorBrush(color), Margin = new Thickness(0, 0, 6, 0) }, Ui.Text(name, 13));
            cb.Click += (_, _) => { if (cb.IsChecked == true) _hidden.Remove(name); else _hidden.Add(name); Draw(); };
            _legend.Children.Add(cb);
            if (!_hidden.Contains(name)) series.Add(new(name, color, pts));
        }
        _chart.Data = series;
        _peak.Text = peak.Value > 0 ? Loc.L($"Peak: {peak.Value:0} players on {peak.Name} ({peak.Time.ToString("g", Loc.Culture)})", $"Höchststand: {peak.Value:0} Spieler auf {peak.Name} ({peak.Time.ToString("g", Loc.Culture)})") : "";
    }
}

/// <summary>All players ever seen on the ARK servers: who is online, play time, last seen; sessions per player.</summary>
public sealed class ArkPlayersPage : UserControl, IPage
{
    public sealed record Player(string Id, string Name, string Online, string LastSeen, DateTime Last, double Hours, string Servers, string Others);

    private readonly AppModel _model = AppModel.Shared;
    private readonly DataGrid _grid = new();
    private readonly ListView _sessions = new() { BorderThickness = new Thickness(0), Background = Brushes.Transparent };
    private readonly TextBlock _sessionTitle = new() { FontSize = 16, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 4) };
    private readonly TextBlock _sessionInfo = new() { Style = Ui.Res("Caption"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 10) };
    private readonly StackPanel _toolbar = new() { Orientation = Orientation.Horizontal };
    private readonly CheckBox _onlyOnline = new() { Content = Loc.L("Only online", "Nur online"), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0) };
    private readonly TextBox _search = new() { Width = 200 };
    private List<Player> _all = [];

    public string Title => Loc.L("Players", "Spieler");
    public string Subtitle => Loc.L($"{_all.Count} known · {_all.Count(p => p.Online.Length > 0)} online", $"{_all.Count} bekannt · {_all.Count(p => p.Online.Length > 0)} online");
    public FrameworkElement? Toolbar => _toolbar;

    public ArkPlayersPage()
    {
        _toolbar.Children.Add(_onlyOnline);
        _toolbar.Children.Add(_search);
        _search.ToolTip = Loc.L("Name or ID", "Name oder ID");
        _search.TextChanged += (_, _) => Fill();
        _onlyOnline.Click += (_, _) => Fill();

        _grid.AutoGenerateColumns = false;
        _grid.IsReadOnly = true;
        _grid.HeadersVisibility = DataGridHeadersVisibility.Column;
        _grid.GridLinesVisibility = DataGridGridLinesVisibility.None;
        _grid.BorderThickness = new Thickness(0);
        _grid.Background = Brushes.Transparent;
        _grid.RowHeight = 34;
        _grid.SelectionMode = DataGridSelectionMode.Single;
        Col(Loc.L("Name", "Name"), nameof(Player.Name), 0);
        Col(Loc.L("Online on", "Online auf"), nameof(Player.Online), 130);
        Col(Loc.L("Last seen", "Zuletzt"), nameof(Player.LastSeen), 140, nameof(Player.Last));
        Col(Loc.L("Hours", "Stunden"), nameof(Player.Hours), 80);
        Col(Loc.L("Servers", "Server"), nameof(Player.Servers), 0);
        _grid.SelectionChanged += async (_, _) => { if (_grid.SelectedItem is Player p) await LoadSessions(p); };

        var g = new Grid();
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.6, GridUnitType.Star) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(16) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 260 });
        g.Children.Add(_grid);
        var side = new DockPanel();
        DockPanel.SetDock(_sessionTitle, Dock.Top);
        DockPanel.SetDock(_sessionInfo, Dock.Top);
        side.Children.Add(_sessionTitle);
        side.Children.Add(_sessionInfo);
        side.Children.Add(_sessions);
        _sessionInfo.Text = Loc.L("Select a player to see their sessions.", "Wähle einen Spieler, um seine Sitzungen zu sehen.");
        var card = Ui.Card(side, new Thickness(0));
        Grid.SetColumn(card, 2);
        g.Children.Add(card);
        Content = g;
        Loaded += async (_, _) => await Load();
    }

    private void Col(string header, string path, double width, string? sort = null) => _grid.Columns.Add(new DataGridTextColumn
    {
        Header = header,
        Binding = new Binding(path),
        SortMemberPath = sort ?? path,
        Width = width > 0 ? new DataGridLength(width) : new DataGridLength(1, DataGridLengthUnitType.Star),
        ElementStyle = new Style(typeof(TextBlock)) { Setters = { new Setter(VerticalAlignmentProperty, VerticalAlignment.Center), new Setter(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis) } },
    });

    public void ServersChanged() { }
    public void Leave() { }

    private async Task Load()
    {
        try
        {
            var list = _model.Demo ? DemoPlayers() : await _model.Get("api/spieler");
            _all = J.Objects(list).Select(o =>
            {
                var last = J.Date(o["zuletzt"]) ?? DateTime.MinValue;
                var names = J.Strings(o["namen"]);
                return new Player(J.Str(o["id"]), J.Str(o["name"]), J.Str(o["online"]), J.Str(o["online"]).Length > 0 ? "online" : Format.Ago(last), last,
                                  J.Dbl(o["stunden"]) ?? 0, string.Join(", ", J.Strings(o["server"])), string.Join(", ", names.Where(n => n != J.Str(o["name"]))));
            }).ToList();
            Fill();
            MainWindow.Current?.UpdateHeader();
        }
        catch (Exception e) { _model.LastError = AppModel.Message(e); }
    }

    private void Fill()
    {
        var q = _search.Text.Trim();
        _grid.ItemsSource = _all.Where(p => (_onlyOnline.IsChecked != true || p.Online.Length > 0)
                                            && (q.Length == 0 || p.Name.Contains(q, StringComparison.OrdinalIgnoreCase) || p.Id.Contains(q, StringComparison.OrdinalIgnoreCase) || p.Others.Contains(q, StringComparison.OrdinalIgnoreCase)))
                                .ToList();
    }

    private async Task LoadSessions(Player p)
    {
        _sessionTitle.Text = p.Name;
        _sessions.Items.Clear();
        try
        {
            var list = _model.Demo ? new JsonArray(new JsonObject { ["server"] = "TheIsland", ["beginn"] = "2026-12-16 19:02", ["ende"] = "online", ["minuten"] = 128 },
                                                   new JsonObject { ["server"] = "Ragnarok", ["beginn"] = "2026-12-15 20:11", ["ende"] = "2026-12-15 23:40", ["minuten"] = 209 })
                                   : await _model.Get("api/sessions?id=" + J.Q(p.Id));
            var rows = J.Objects(list);
            var total = rows.Sum(r => J.Int(r["minuten"]) ?? 0);
            _sessionInfo.Text = $"ID {p.Id}\n" + Loc.L($"{total / 60} h in {rows.Count} sessions", $"{total / 60} h in {rows.Count} Sitzungen")
                                + (p.Others.Length > 0 ? "\n" + Loc.L("Also known as: ", "Auch bekannt als: ") + p.Others : "");
            foreach (var r in Enumerable.Reverse(rows))
            {
                var s = new StackPanel { Margin = new Thickness(0, 3, 0, 3) };
                s.Children.Add(Ui.Text(J.Str(r["server"]), 13, bold: true));
                s.Children.Add(Ui.Caption($"{J.Str(r["beginn"])} – {J.Str(r["ende"])} · {J.Str(r["minuten"])} min"));
                _sessions.Items.Add(s);
            }
        }
        catch (Exception e) { _sessionInfo.Text = AppModel.Message(e); }
    }

    private static JsonNode DemoPlayers()
    {
        var a = new JsonArray();
        var names = new[] { "Shira", "Kiro", "Mala", "Tobi", "Rex", "Nova", "Juna", "Ari", "Fenn", "Lio" };
        for (var i = 0; i < names.Length; i++)
            a.Add(new JsonObject
            {
                ["id"] = $"000{i}2f7c9b1e4d{i}a8", ["name"] = names[i], ["namen"] = new JsonArray(names[i]), ["zuletzt"] = DateTime.Now.AddHours(-i * 7).ToString("s"),
                ["stunden"] = 140 - i * 12.5, ["server"] = new JsonArray("TheIsland", "Ragnarok"), ["online"] = i < 4 ? (i % 2 == 0 ? "TheIsland" : "Ragnarok") : null,
            });
        return a;
    }
}

/// <summary>Message to the players of one or all ARK servers.</summary>
public sealed class BroadcastPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly ComboBox _target = new() { Width = 260, HorizontalAlignment = HorizontalAlignment.Left };
    private readonly TextBox _text = new() { MaxLength = 300, AcceptsReturn = false, Height = 90, TextWrapping = TextWrapping.Wrap, VerticalContentAlignment = VerticalAlignment.Top };
    private readonly TextBlock _count = new() { Style = Ui.Res("Caption"), HorizontalAlignment = HorizontalAlignment.Right };
    private readonly TextBlock _result = new() { TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 12, 0, 0) };

    public string Title => Loc.L("Send message", "Nachricht senden");
    public string Subtitle => Loc.L("Appears in the chat of every player on the chosen servers", "Erscheint im Chat aller Spieler auf den gewählten Servern");
    public FrameworkElement? Toolbar => null;

    public BroadcastPage()
    {
        _target.Items.Add(new ComboBoxItem { Content = Loc.L("All online ARK servers", "Alle laufenden ARK-Server"), Tag = "alle" });
        foreach (var s in _model.Servers.Where(s => s.IsArk && s.Online)) _target.Items.Add(new ComboBoxItem { Content = $"{s.Name}  ({s.PlayersText})", Tag = s.Name });
        _target.SelectedIndex = 0;
        _text.TextChanged += (_, _) => _count.Text = $"{_text.Text.Length} / 300";
        _count.Text = "0 / 300";
        var p = new StackPanel { MaxWidth = 720, HorizontalAlignment = HorizontalAlignment.Left };
        p.Children.Add(Ui.Text(Loc.L("Servers", "Server"), 14, bold: true));
        _target.Margin = new Thickness(0, 6, 0, 16);
        p.Children.Add(_target);
        p.Children.Add(Ui.Text(Loc.L("Message", "Nachricht"), 14, bold: true));
        _text.Margin = new Thickness(0, 6, 0, 4);
        p.Children.Add(_text);
        p.Children.Add(_count);
        var send = Ui.Button(Loc.L("Send", "Senden"), Send, "", accent: true);
        send.HorizontalAlignment = HorizontalAlignment.Left;
        send.Margin = new Thickness(0, 12, 0, 0);
        p.Children.Add(send);
        p.Children.Add(_result);
        p.Children.Add(Ui.Section(Loc.L("Quick messages", "Schnellnachrichten")));
        var quick = new WrapPanel();
        foreach (var q in new[]
        {
            Loc.L("Server restart in 10 minutes – please find a safe spot.", "Server-Neustart in 10 Minuten – bitte sucht euch einen sicheren Platz."),
            Loc.L("Update coming soon, the server will restart briefly.", "Gleich kommt ein Update, der Server startet kurz neu."),
            Loc.L("Have fun on Nightwish Gaming!", "Viel Spaß auf Nightwish Gaming!"),
        })
        {
            var b = new Button { Content = new TextBlock { Text = q, TextWrapping = TextWrapping.Wrap, MaxWidth = 300 }, Margin = new Thickness(0, 0, 8, 8), Padding = new Thickness(10, 6, 10, 6) };
            b.Click += (_, _) => _text.Text = q;
            quick.Children.Add(b);
        }
        p.Children.Add(quick);
        Content = Ui.Scroll(p);
    }

    public void ServersChanged() { }
    public void Leave() { }

    private async Task Send()
    {
        var t = _text.Text.Trim();
        if (t.Length == 0) return;
        var target = (string)((ComboBoxItem)_target.SelectedItem).Tag;
        _result.Text = _model.Demo ? "Demo" : await _model.Send("api/nachricht", new() { ["server"] = target, ["text"] = t });
        _text.Clear();
    }
}

/// <summary>Start, save, update or stop all ARK servers at once.</summary>
public sealed class ArkAllPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;

    public string Title => Loc.L("All ARK servers", "Alle ARK-Server");
    public string Subtitle => Loc.L("Actions for every ARK server at once", "Aktionen für alle ARK-Server auf einmal");
    public FrameworkElement? Toolbar => null;

    public ArkAllPage()
    {
        var p = new StackPanel();
        Row(p, "", Loc.L("Start all", "Alle starten"), Loc.L("Starts every ARK server that is off, one after another.", "Startet alle ARK-Server, die aus sind, nacheinander."), "start");
        Row(p, "", Loc.L("Save all", "Alle speichern"), Loc.L("Saves the world on every running server.", "Speichert die Welt auf allen laufenden Servern."), "saveworld");
        Row(p, "", Loc.L("Update all", "Alle aktualisieren"), Loc.L("Installs the newest ARK version; players are warned 10 minutes before.", "Installiert die neueste ARK-Version; Spieler werden 10 Minuten vorher gewarnt."), "update");
        Row(p, "", Loc.L("Stop all", "Alle stoppen"), Loc.L("Saves and stops every server; players are warned 5 minutes before.", "Speichert und stoppt alle Server; Spieler werden 5 Minuten vorher gewarnt."), "stop");
        Content = Ui.Scroll(p);
    }

    private void Row(Panel p, string glyph, string title, string description, string action)
    {
        var b = Ui.Button(title, async () =>
        {
            if (!Ui.Confirm(Loc.L($"{title}: really run this for all ARK servers?", $"{title}: wirklich für alle ARK-Server ausführen?"))) return;
            Ui.Message(_model.Demo ? "Demo" : await _model.Send("api/alle", new() { ["aktion"] = action }));
            await _model.Refresh();
        }, accent: action == "start");
        b.MinWidth = 160;
        p.Children.Add(Ui.SettingRow(title, description, b, glyph));
    }

    public void ServersChanged() { }
    public void Leave() { }
}
