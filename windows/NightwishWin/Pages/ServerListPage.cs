using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>Table of the servers of one game, like the overview in the web interface. Double-click opens a server.</summary>
public sealed class ServerListPage : UserControl, IPage
{
    public sealed record Row(GameServer S)
    {
        public string Name => S.Name;
        public string Status => S.StatusText;
        public Brush Dot => MainWindow.StatusBrush(S.StatusKind);
        public Brush StatusColor => S.StatusKind == "ok" ? MainWindow.StatusBrush("ok") : S.StatusKind == "busy" ? MainWindow.StatusBrush("busy") : (Brush)Application.Current.FindResource("TextFillColorSecondaryBrush");
        public string Players => S.PlayersText;
        public int PlayerSort => S.Online ? S.Players : -1;
        public string Detail => S.Detail;
        public string Version => S.Version;
        public string UpdateTag => S.UpdateStatus switch { "update" => "Update", "neustart" => Loc.L("Restart pending", "Neustart nötig"), _ => "" };
        public Visibility UpdateVisible => UpdateTag.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        public string Uptime => S.UptimeText;
        public double UptimeSort => S.Since is DateTime d ? (DateTime.Now - d).TotalMinutes : -1;
        public string Load => S.Online && S.RamGB is double r ? $"{S.Cpu ?? 0:0} % · {r:0.#} GB" : "";
    }

    private readonly AppModel _model = AppModel.Shared;
    private readonly string _game;
    private readonly DataGrid _grid = new();
    private readonly TextBox _search = new() { Width = 200 };
    private readonly StackPanel _toolbar = new() { Orientation = Orientation.Horizontal };
    private readonly Button _start, _restart, _stop;
    private readonly TextBlock _empty = new() { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Style = Ui.Res("Caption"), FontSize = 14 };

    public string Title => _game == "ark" ? Loc.L("ARK overview", "ARK-Übersicht") : Games.Title(_game);
    public string Subtitle
    {
        get
        {
            var l = _model.Servers.Where(s => s.Game == _game).ToList();
            return Loc.L($"{l.Count(s => s.Online)} of {l.Count} online · {l.Sum(s => s.Players)} players", $"{l.Count(s => s.Online)} von {l.Count} online · {l.Sum(s => s.Players)} Spieler");
        }
    }
    public FrameworkElement? Toolbar => _toolbar;

    public ServerListPage(string game)
    {
        _game = game;
        _search.SetValue(FrameworkElement.ToolTipProperty, Loc.L("Search servers", "Server suchen"));
        _search.TextChanged += (_, _) => Fill();
        _start = Ui.Button(Loc.L("Start", "Starten"), () => Act("start"), "");
        _restart = Ui.Button(Loc.L("Restart", "Neu starten"), () => Act("restart"), "");
        _stop = Ui.Button(Loc.L("Stop", "Stoppen"), () => Act("stop"), "");
        var searchBox = new Grid { Margin = new Thickness(0, 0, 6, 0) };
        searchBox.Children.Add(_search);
        var hint = new TextBlock { Text = Loc.L("Search", "Suchen"), Style = Ui.Res("Caption"), Margin = new Thickness(11, 0, 0, 0), IsHitTestVisible = false };
        searchBox.Children.Add(hint);
        _search.TextChanged += (_, _) => hint.Visibility = _search.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        _toolbar.Children.Add(searchBox);
        if (_model.Permissions.CanControl(game)) { _toolbar.Children.Add(_start); _toolbar.Children.Add(_restart); _toolbar.Children.Add(_stop); }

        _grid.AutoGenerateColumns = false;
        _grid.IsReadOnly = true;
        _grid.HeadersVisibility = DataGridHeadersVisibility.Column;
        _grid.GridLinesVisibility = DataGridGridLinesVisibility.None;
        _grid.SelectionMode = DataGridSelectionMode.Extended;
        _grid.CanUserResizeRows = false;
        _grid.BorderThickness = new Thickness(0);
        _grid.Background = Brushes.Transparent;
        _grid.RowHeight = 36;
        _grid.Columns.Add(NameColumn());
        _grid.Columns.Add(TextColumn(Loc.L("Status", "Status"), nameof(Row.Status), 85, foreground: nameof(Row.StatusColor)));
        _grid.Columns.Add(TextColumn(Loc.L("Players", "Spieler"), nameof(Row.Players), 75, sort: nameof(Row.PlayerSort)));
        _grid.Columns.Add(TextColumn(game == "ark" ? Loc.L("Map · Port", "Karte · Port") : Loc.L("Details · Port", "Details · Port"), nameof(Row.Detail), 0));
        _grid.Columns[3].MinWidth = 120;
        _grid.Columns.Add(VersionColumn());
        _grid.Columns.Add(TextColumn(Loc.L("Load", "Last"), nameof(Row.Load), 115));
        _grid.Columns.Add(TextColumn(Loc.L("Uptime", "Laufzeit"), nameof(Row.Uptime), 90, sort: nameof(Row.UptimeSort)));
        _grid.MouseDoubleClick += (_, e) => { if (e.OriginalSource is FrameworkElement { DataContext: Row r }) MainWindow.OpenServer(r.S.Id); };
        _grid.KeyDown += (_, e) => { if (e.Key == Key.Enter && _grid.SelectedItem is Row r) { e.Handled = true; MainWindow.OpenServer(r.S.Id); } };
        _grid.SelectionChanged += (_, _) => UpdateButtons();
        _grid.ContextMenuOpening += (_, e) => { if (!BuildContextMenu()) e.Handled = true; };
        _grid.ContextMenu = new ContextMenu();

        var root = new Grid();
        root.Children.Add(_grid);
        root.Children.Add(_empty);
        Content = root;
        Loaded += (_, _) => Fill();
    }

    public void ServersChanged() => Fill();
    public void Leave() { }

    private void Fill()
    {
        var selected = _grid.SelectedItems.OfType<Row>().Select(r => r.S.Id).ToHashSet();
        var sort = _grid.Items.SortDescriptions.ToList();
        var q = _search.Text.Trim();
        var rows = _model.Servers.Where(s => s.Game == _game && (q.Length == 0 || s.Name.Contains(q, StringComparison.OrdinalIgnoreCase) || s.Detail.Contains(q, StringComparison.OrdinalIgnoreCase)))
                                 .Select(s => new Row(s)).ToList();
        _grid.ItemsSource = rows;
        foreach (var s in sort) _grid.Items.SortDescriptions.Add(s);
        foreach (var r in rows.Where(r => selected.Contains(r.S.Id))) _grid.SelectedItems.Add(r);
        _empty.Text = rows.Count == 0 ? (q.Length > 0 ? Loc.L("No server matches the search.", "Kein Server passt zur Suche.")
                                                       : Loc.L("No servers yet. Add one in the web interface.", "Noch keine Server. Lege einen im Webinterface an.")) : "";
        _empty.Visibility = rows.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        UpdateButtons();
    }

    private List<GameServer> Selected => _grid.SelectedItems.OfType<Row>().Select(r => r.S).ToList();

    private void UpdateButtons()
    {
        var sel = Selected;
        _start.IsEnabled = sel.Any(s => !s.Online);
        _restart.IsEnabled = sel.Any(s => s.Online);
        _stop.IsEnabled = sel.Any(s => s.Online);
    }

    private async Task Act(string action, List<GameServer>? only = null)
    {
        var targets = (only ?? Selected).Where(s => action == "start" ? !s.Online : s.Online).ToList();
        if (targets.Count == 0) return;
        var names = string.Join(", ", targets.Select(s => s.Name));
        int warn = 0;
        if (action != "start")
        {
            var label = action == "stop" ? Loc.L("Stop", "Stoppen") : Loc.L("Restart", "Neu starten");
            if (Ui.AskWarnMinutes(names, label, targets.Sum(s => s.Players)) is not int m) return;
            warn = m;
        }
        var answers = new List<string>();
        foreach (var s in targets) answers.Add($"{s.Name}: {await _model.Control(s, action, warn)}");
        Ui.Message(string.Join("\n", answers));
    }

    private bool BuildContextMenu()
    {
        var sel = Selected;
        if (sel.Count == 0) return false;
        var m = _grid.ContextMenu!;
        m.Items.Clear();
        MenuItem Item(string text, string glyph, Action a, bool enabled = true)
        {
            var i = new MenuItem { Header = text, Icon = Ui.Icon(glyph, 14), IsEnabled = enabled };
            i.Click += (_, _) => a();
            return i;
        }
        if (sel.Count == 1) m.Items.Add(Item(Loc.L("Open", "Öffnen"), "", () => MainWindow.OpenServer(sel[0].Id)));
        if (_model.Permissions.CanControl(_game))
        {
            m.Items.Add(new Separator());
            m.Items.Add(Item(Loc.L("Start", "Starten"), "", () => _ = Act("start", sel), sel.Any(s => !s.Online)));
            m.Items.Add(Item(Loc.L("Restart", "Neu starten"), "", () => _ = Act("restart", sel), sel.Any(s => s.Online)));
            m.Items.Add(Item(Loc.L("Stop", "Stoppen"), "", () => _ = Act("stop", sel), sel.Any(s => s.Online)));
        }
        m.Items.Add(new Separator());
        m.Items.Add(Item(Loc.L("Copy name", "Namen kopieren"), "", () => Clipboard.SetText(string.Join(Environment.NewLine, sel.Select(s => s.Name)))));
        return true;
    }

    // ---------- columns ----------

    private static DataGridColumn NameColumn()
    {
        var panel = new FrameworkElementFactory(typeof(StackPanel));
        panel.SetValue(StackPanel.OrientationProperty, Orientation.Horizontal);
        panel.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        var dot = new FrameworkElementFactory(typeof(Ellipse));
        dot.SetValue(WidthProperty, 9.0);
        dot.SetValue(HeightProperty, 9.0);
        dot.SetValue(MarginProperty, new Thickness(2, 0, 10, 0));
        dot.SetBinding(Shape.FillProperty, new Binding(nameof(Row.Dot)));
        panel.AppendChild(dot);
        var text = new FrameworkElementFactory(typeof(TextBlock));
        text.SetBinding(TextBlock.TextProperty, new Binding(nameof(Row.Name)));
        text.SetValue(TextBlock.FontWeightProperty, FontWeights.SemiBold);
        panel.AppendChild(text);
        return new DataGridTemplateColumn
        {
            Header = "Server",
            CellTemplate = new DataTemplate { VisualTree = panel },
            SortMemberPath = nameof(Row.Name),
            Width = new DataGridLength(1.2, DataGridLengthUnitType.Star),
            MinWidth = 120,
        };
    }

    private static DataGridColumn VersionColumn()
    {
        var panel = new FrameworkElementFactory(typeof(StackPanel));
        panel.SetValue(StackPanel.OrientationProperty, Orientation.Horizontal);
        panel.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        var text = new FrameworkElementFactory(typeof(TextBlock));
        text.SetBinding(TextBlock.TextProperty, new Binding(nameof(Row.Version)));
        panel.AppendChild(text);
        var tag = new FrameworkElementFactory(typeof(Border));
        tag.SetValue(Border.CornerRadiusProperty, new CornerRadius(4));
        tag.SetValue(Border.BackgroundProperty, new SolidColorBrush(Color.FromArgb(48, 0xE8, 0xB6, 0x40)));
        tag.SetValue(Border.PaddingProperty, new Thickness(6, 1, 6, 1));
        tag.SetValue(MarginProperty, new Thickness(8, 0, 0, 0));
        tag.SetBinding(VisibilityProperty, new Binding(nameof(Row.UpdateVisible)));
        var tagText = new FrameworkElementFactory(typeof(TextBlock));
        tagText.SetBinding(TextBlock.TextProperty, new Binding(nameof(Row.UpdateTag)));
        tagText.SetValue(TextBlock.FontSizeProperty, 11.0);
        tagText.SetValue(TextBlock.ForegroundProperty, new SolidColorBrush(Color.FromRgb(0xC8, 0x8A, 0x10)));
        tag.AppendChild(tagText);
        panel.AppendChild(tag);
        return new DataGridTemplateColumn
        {
            Header = "Version",
            CellTemplate = new DataTemplate { VisualTree = panel },
            SortMemberPath = nameof(Row.Version),
            Width = new DataGridLength(115),
        };
    }

    private static DataGridColumn TextColumn(string header, string path, double width, string? sort = null, string? foreground = null)
    {
        var style = new Style(typeof(TextBlock));
        style.Setters.Add(new Setter(VerticalAlignmentProperty, VerticalAlignment.Center));
        style.Setters.Add(new Setter(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis));
        if (foreground is not null) style.Setters.Add(new Setter(TextBlock.ForegroundProperty, new Binding(foreground)));
        return new DataGridTextColumn
        {
            Header = header,
            Binding = new Binding(path),
            SortMemberPath = sort ?? path,
            ElementStyle = style,
            Width = width > 0 ? new DataGridLength(width) : new DataGridLength(1, DataGridLengthUnitType.Star),
        };
    }
}
