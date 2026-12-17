using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>What happened on the Servermanager: who started, stopped, changed what (action log, admins only).</summary>
public sealed class ActivityPage : UserControl, IPage
{
    public sealed record Entry(DateTime Time, string When, string Who, string What, string Details, string Ip);

    private readonly AppModel _model = AppModel.Shared;
    private readonly DataGrid _grid = new();
    private readonly TextBox _filter = new() { Width = 220 };
    private readonly StackPanel _toolbar = new() { Orientation = Orientation.Horizontal };
    private readonly TextBlock _info = new() { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Style = Ui.Res("Caption"), FontSize = 14, TextWrapping = TextWrapping.Wrap };
    private List<Entry> _all = [];

    public string Title => Loc.L("Activity", "Aktivität");
    public string Subtitle => Loc.L("Who did what on the Servermanager", "Wer hat was am Servermanager gemacht");
    public FrameworkElement? Toolbar => _toolbar;

    public ActivityPage()
    {
        _filter.ToolTip = Loc.L("Filter (user, server, action)", "Filtern (Benutzer, Server, Aktion)");
        _filter.TextChanged += (_, _) => Fill();
        _toolbar.Children.Add(_filter);
        _toolbar.Children.Add(Ui.Button("", Load, ""));
        _grid.AutoGenerateColumns = false;
        _grid.IsReadOnly = true;
        _grid.HeadersVisibility = DataGridHeadersVisibility.Column;
        _grid.GridLinesVisibility = DataGridGridLinesVisibility.None;
        _grid.BorderThickness = new Thickness(0);
        _grid.Background = Brushes.Transparent;
        Col(Loc.L("When", "Wann"), nameof(Entry.When), 130, nameof(Entry.Time));
        Col(Loc.L("Who", "Wer"), nameof(Entry.Who), 120);
        Col(Loc.L("Action", "Aktion"), nameof(Entry.What), 200);
        Col(Loc.L("Details", "Details"), nameof(Entry.Details), 0);
        Col("IP", nameof(Entry.Ip), 140);
        var g = new Grid();
        g.Children.Add(_grid);
        g.Children.Add(_info);
        Content = g;
        Loaded += async (_, _) => await Load();
    }

    private void Col(string header, string path, double width, string? sort = null) => _grid.Columns.Add(new DataGridTextColumn
    {
        Header = header,
        Binding = new Binding(path),
        SortMemberPath = sort ?? path,
        Width = width > 0 ? new DataGridLength(width) : new DataGridLength(1, DataGridLengthUnitType.Star),
        ElementStyle = new Style(typeof(TextBlock)) { Setters = { new Setter(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis), new Setter(ToolTipProperty, new Binding(path)) } },
    });

    public void ServersChanged() { }
    public void Leave() { }

    private async Task Load()
    {
        if (!_model.Permissions.IsAdmin) { _info.Text = Loc.L("Only admins see the activity log.", "Nur Admins sehen das Aktionsprotokoll."); return; }
        try
        {
            var r = _model.Demo ? Demo() : await _model.Get("api/aktionen?n=500");
            _all = J.Objects(r["liste"]).Select(o =>
            {
                var t = J.Date(o["zeit"]) ?? DateTime.MinValue;
                var (what, details) = Describe(J.Str(o["pfad"]), J.Str(o["details"]));
                return new Entry(t, t.ToString(Loc.German ? "dd.MM. HH:mm:ss" : "MMM d HH:mm:ss"), J.Str(o["wer"]), what, details, J.Str(o["ip"]));
            }).ToList();
            Fill();
        }
        catch (Exception e) { _info.Text = AppModel.Message(e); }
    }

    private void Fill()
    {
        var q = _filter.Text.Trim();
        var list = _all.Where(e => q.Length == 0 || $"{e.Who} {e.What} {e.Details}".Contains(q, StringComparison.OrdinalIgnoreCase)).ToList();
        _grid.ItemsSource = list;
        _info.Text = list.Count == 0 && _all.Count == 0 ? Loc.L("Nothing logged yet.", "Noch nichts protokolliert.") : "";
    }

    /// <summary>Turns "/api/steuerung" + {"aktion":"stop","server":"TheIsland"} into "Stop · TheIsland".</summary>
    public static (string What, string Details) Describe(string path, string details)
    {
        JsonObject? b = null;
        try { b = JsonNode.Parse(details) as JsonObject; } catch (JsonException) { }
        var action = J.Str(b?["aktion"]);
        var target = J.Str(b?["server"]) is { Length: > 0 } s ? s : J.Str(b?["id"]) is { Length: > 0 } id ? id : J.Str(b?["name"]);
        var name = path switch
        {
            "/api/steuerung" or "/api/spiel/steuerung" => action switch
            {
                "start" => Loc.L("Start", "Start"), "stop" => Loc.L("Stop", "Stopp"), "restart" => Loc.L("Restart", "Neustart"),
                "update" => "Update", "backup" => "Backup", "saveworld" or "save" => Loc.L("Save world", "Welt speichern"), "kill" => Loc.L("Kill", "Hart beenden"),
                "nachricht" => Loc.L("Message", "Nachricht"), _ => action,
            },
            "/api/arkbefehl" or "/api/spiel/befehl" => Loc.L("Console command", "Konsolenbefehl"),
            "/api/nachricht" => Loc.L("Message", "Nachricht"),
            "/api/alle" => Loc.L("All ARK servers: ", "Alle ARK-Server: ") + action,
            "/api/benutzer" => Loc.L("Users: ", "Benutzer: ") + action,
            "/api/backups" or "/api/spiel/backups" => "Backup: " + action,
            "/api/profil" or "/api/spiel/einstellungen" or "/api/spiel/properties" or "/api/ini" => Loc.L("Settings changed", "Einstellungen geändert"),
            "/api/mods" or "/api/spiel/mods" => "Mods: " + action,
            "/api/rootneustart" => Loc.L("Root restart", "Root-Neustart"),
            _ => path.Replace("/api/", ""),
        };
        var extra = J.Str(b?["befehl"]) is { Length: > 0 } cmd ? cmd : J.Str(b?["text"]) is { Length: > 0 } txt ? "„" + txt + "“" : "";
        return (name, string.Join(" · ", new[] { target, extra }.Where(x => x.Length > 0)) is { Length: > 0 } d ? d : details);
    }

    private static JsonNode Demo()
    {
        var a = new JsonArray();
        void Add(int min, string who, string path, string det) => a.Add(new JsonObject { ["zeit"] = DateTime.Now.AddMinutes(-min).ToString("s"), ["wer"] = who, ["ip"] = "Proxy/10.66.0.1", ["pfad"] = path, ["details"] = det });
        Add(3, "Luca", "/api/steuerung", "{\"aktion\":\"restart\",\"minuten\":5,\"server\":\"Extinction\"}");
        Add(18, "Shira", "/api/nachricht", "{\"server\":\"alle\",\"text\":\"Gleich Neustart!\"}");
        Add(42, "Luca", "/api/arkbefehl", "{\"befehl\":\"ListPlayers\",\"server\":\"TheIsland\"}");
        Add(65, "Luca", "/api/spiel/steuerung", "{\"aktion\":\"start\",\"id\":\"mc1\"}");
        Add(180, "Luca", "/api/benutzer", "{\"aktion\":\"speichern\",\"name\":\"Shira\"}");
        return new JsonObject { ["liste"] = a };
    }
}

/// <summary>Users of the Servermanager (admins): unlock, rights per game, password, delete, create.</summary>
public sealed class UsersPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly StackPanel _list = new();
    private readonly StackPanel _toolbar = new() { Orientation = Orientation.Horizontal };

    public string Title => Loc.L("Users", "Benutzer");
    public string Subtitle => Loc.L("Accounts and their rights per game", "Konten und ihre Rechte pro Spiel");
    public FrameworkElement? Toolbar => _toolbar;

    private static readonly string[] LevelNames = ["–", Loc.L("View", "Ansehen"), Loc.L("Control", "Steuern"), Loc.L("Manage", "Verwalten")];

    public UsersPage()
    {
        _toolbar.Children.Add(Ui.Button(Loc.L("New user", "Neuer Benutzer"), NewUser, "", accent: true));
        Content = Ui.Scroll(_list);
        Loaded += async (_, _) => await Load();
    }

    public void ServersChanged() { }
    public void Leave() { }

    private async Task Load()
    {
        _list.Children.Clear();
        try
        {
            var users = _model.Demo ? new JsonArray(
                new JsonObject { ["name"] = "Luca", ["rechte"] = new JsonArray("admin"), ["aktiv"] = true, ["letzterLogin"] = DateTime.Now.ToString("s") },
                new JsonObject { ["name"] = "Shira", ["rechte"] = new JsonArray("ark", "minecraft:steuern"), ["aktiv"] = true, ["letzterLogin"] = DateTime.Now.AddDays(-1).ToString("s") },
                new JsonObject { ["name"] = "Neuling", ["rechte"] = new JsonArray(), ["aktiv"] = false })
                : await _model.Get("api/benutzer");
            foreach (var u in J.Objects(users)) _list.Children.Add(UserCard(u));
        }
        catch (Exception e) { _list.Children.Add(Ui.Text(AppModel.Message(e), wrap: true)); }
    }

    private static int Level(List<string> rights, string game)
    {
        if (rights.Contains("admin") || rights.Contains(game)) return 3;
        if (rights.Contains(game + ":steuern")) return 2;
        return rights.Contains(game + ":ansehen") ? 1 : 0;
    }

    private UIElement UserCard(JsonObject u)
    {
        var name = J.Str(u["name"]);
        var rights = J.Strings(u["rechte"]).Where(r => r is not ("spieler" or "nachricht" or "steuern" or "servermanager")).ToList();
        var exp = new Expander { Margin = new Thickness(0, 0, 0, 6) };
        var head = new DockPanel();
        var state = new TextBlock
        {
            Text = !J.Bool(u["aktiv"]) ? Loc.L("Waiting for unlock", "Wartet auf Freischaltung") : rights.Contains("admin") ? "Admin" : Summary(rights),
            Style = Ui.Res("Caption"), Margin = new Thickness(16, 0, 0, 0),
        };
        DockPanel.SetDock(state, Dock.Right);
        head.Children.Add(state);
        head.Children.Add(Ui.Row(Ui.Dot(J.Bool(u["aktiv"]) ? "ok" : "busy", 8), new TextBlock { Text = name, FontWeight = FontWeights.SemiBold, Margin = new Thickness(10, 0, 0, 0) }));
        exp.Header = head;

        var body = new StackPanel { Margin = new Thickness(0, 10, 0, 6) };
        var active = new CheckBox { Content = Loc.L("Unlocked", "Freigeschaltet"), IsChecked = J.Bool(u["aktiv"]) };
        var admin = new CheckBox { Content = Loc.L("Administrator (everything)", "Administrator (alles)"), IsChecked = rights.Contains("admin"), Margin = new Thickness(0, 6, 0, 10) };
        body.Children.Add(active);
        body.Children.Add(admin);
        if (J.Date(u["letzterLogin"]) is DateTime last) body.Children.Add(Ui.Caption(Loc.L("Last sign-in: ", "Letzte Anmeldung: ") + last.ToString("g", Loc.Culture)));
        if (J.Str(u["startPw"]) is { Length: > 0 } sp) body.Children.Add(new TextBox { Text = Loc.L("Start password: ", "Startpasswort: ") + sp, IsReadOnly = true, BorderThickness = new Thickness(0), Background = Brushes.Transparent, Margin = new Thickness(0, 4, 0, 0) });

        var grid = new Grid { Margin = new Thickness(0, 10, 0, 0) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(200) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(160) });
        var boxes = new Dictionary<string, ComboBox>();
        var row = 0;
        foreach (var g in Games.Order.Where(g => _model.Demo || _model.GamesShown.Contains(g) || Level(rights, g) > 0))
        {
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            var label = Ui.Text(Games.Title(g), 13);
            Grid.SetRow(label, row);
            grid.Children.Add(label);
            var cb = new ComboBox { Margin = new Thickness(0, 2, 0, 2), IsEnabled = admin.IsChecked != true };
            foreach (var l in LevelNames) cb.Items.Add(l);
            cb.SelectedIndex = Level(rights, g);
            Grid.SetRow(cb, row);
            Grid.SetColumn(cb, 1);
            grid.Children.Add(cb);
            boxes[g] = cb;
            row++;
        }
        admin.Click += (_, _) => { foreach (var b in boxes.Values) b.IsEnabled = admin.IsChecked != true; };
        body.Children.Add(grid);

        var buttons = new WrapPanel { Margin = new Thickness(0, 14, 0, 0) };
        var save = Ui.Button(Loc.L("Save", "Speichern"), async () =>
        {
            var r = new List<string>();
            if (admin.IsChecked == true) r.Add("admin");
            else foreach (var (g, b) in boxes) r.Add(b.SelectedIndex switch { 3 => g, 2 => g + ":steuern", 1 => g + ":ansehen", _ => "" });
            Ui.Message(_model.Demo ? "Demo" : await _model.Send("api/benutzer", new() { ["aktion"] = "speichern", ["name"] = name, ["rechte"] = r.Where(x => x.Length > 0).ToArray(), ["aktiv"] = active.IsChecked == true }));
            await Load();
        }, accent: true);
        save.Margin = new Thickness(0);
        buttons.Children.Add(save);
        buttons.Children.Add(Ui.Button(Loc.L("Set password …", "Passwort setzen …"), async () =>
        {
            var pw = PasswordDialog.Ask(Loc.L($"New password for {name}", $"Neues Passwort für {name}"));
            if (pw is null) return;
            Ui.Message(_model.Demo ? "Demo" : await _model.Send("api/benutzer", new() { ["aktion"] = "passwort", ["name"] = name, ["passwort"] = pw }));
        }));
        if (name != _model.Me)
            buttons.Children.Add(Ui.Button(Loc.L("Delete", "Löschen"), async () =>
            {
                if (!Ui.Confirm(Loc.L($"Delete {name}? This cannot be undone.", $"{name} löschen? Das lässt sich nicht rückgängig machen."))) return;
                Ui.Message(_model.Demo ? "Demo" : await _model.Send("api/benutzer", new() { ["aktion"] = "loeschen", ["name"] = name }));
                await Load();
            }, ""));
        body.Children.Add(buttons);
        exp.Content = body;
        return Ui.Card(exp, new Thickness(0, 0, 0, 6));
    }

    private static string Summary(List<string> rights)
    {
        var parts = Games.Order.Select(g => (g, l: Level(rights, g))).Where(x => x.l > 0).Select(x => $"{Games.Short(x.g)}: {LevelNames[x.l]}").ToList();
        return parts.Count == 0 ? Loc.L("No rights", "Keine Rechte") : string.Join(" · ", parts);
    }

    private async Task NewUser()
    {
        var dlg = new NewUserDialog { Owner = Window.GetWindow(this) };
        if (dlg.ShowDialog() != true) return;
        try
        {
            if (!_model.Demo) await _model.Post("api/benutzer", new() { ["aktion"] = "anlegen", ["name"] = dlg.UserName, ["passwort"] = dlg.Password, ["rechte"] = Array.Empty<string>() });
            await Load();
            Ui.Message(Loc.L($"{dlg.UserName} was created. Set the rights in the list.", $"{dlg.UserName} wurde angelegt. Setze die Rechte in der Liste."));
        }
        catch (Exception e) { Ui.Message(AppModel.Message(e)); }
    }
}

/// <summary>Asks for a password (min. 8 characters) twice.</summary>
public sealed class PasswordDialog : Window
{
    private readonly PasswordBox _a = new(), _b = new();
    private readonly TextBlock _err = new() { Foreground = (Brush)Application.Current.FindResource("StatusError"), Margin = new Thickness(0, 8, 0, 0) };

    private PasswordDialog(string title)
    {
        Title = title;
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        var p = new StackPanel { Margin = new Thickness(24), Width = 320 };
        p.Children.Add(Ui.Text(title, 15, bold: true, wrap: true));
        p.Children.Add(new TextBlock { Text = Loc.L("Password (min. 8 characters)", "Passwort (mind. 8 Zeichen)"), Margin = new Thickness(0, 14, 0, 4) });
        p.Children.Add(_a);
        p.Children.Add(new TextBlock { Text = Loc.L("Repeat", "Wiederholen"), Margin = new Thickness(0, 10, 0, 4) });
        p.Children.Add(_b);
        p.Children.Add(_err);
        var ok = new Button { Content = "OK", IsDefault = true, Padding = new Thickness(18, 6, 18, 6), Margin = new Thickness(0, 0, 8, 0) };
        if (Application.Current.TryFindResource("AccentButtonStyle") is Style s) ok.Style = s;
        ok.Click += (_, _) =>
        {
            if (_a.Password.Length < 8) _err.Text = Loc.L("At least 8 characters.", "Mindestens 8 Zeichen.");
            else if (_a.Password != _b.Password) _err.Text = Loc.L("The passwords differ.", "Die Passwörter sind verschieden.");
            else DialogResult = true;
        };
        var cancel = new Button { Content = Loc.L("Cancel", "Abbrechen"), IsCancel = true, Padding = new Thickness(18, 6, 18, 6) };
        p.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 16, 0, 0), Children = { ok, cancel } });
        Content = p;
        Loaded += (_, _) => _a.Focus();
    }

    public static string? Ask(string title)
    {
        var d = new PasswordDialog(title) { Owner = MainWindow.Current };
        return d.ShowDialog() == true ? d._a.Password : null;
    }
}

public sealed class NewUserDialog : Window
{
    private readonly TextBox _name = new();
    private readonly PasswordBox _pw = new();
    private readonly TextBlock _err = new() { Foreground = (Brush)Application.Current.FindResource("StatusError"), Margin = new Thickness(0, 8, 0, 0) };
    public string UserName => _name.Text.Trim();
    public string Password => _pw.Password;

    public NewUserDialog()
    {
        Title = Loc.L("New user", "Neuer Benutzer");
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        var p = new StackPanel { Margin = new Thickness(24), Width = 320 };
        p.Children.Add(Ui.Text(Title, 15, bold: true));
        p.Children.Add(new TextBlock { Text = Loc.L("Name", "Name"), Margin = new Thickness(0, 14, 0, 4) });
        p.Children.Add(_name);
        p.Children.Add(new TextBlock { Text = Loc.L("Start password (min. 8)", "Startpasswort (mind. 8)"), Margin = new Thickness(0, 10, 0, 4) });
        p.Children.Add(_pw);
        p.Children.Add(_err);
        var ok = new Button { Content = Loc.L("Create", "Anlegen"), IsDefault = true, Padding = new Thickness(18, 6, 18, 6), Margin = new Thickness(0, 0, 8, 0) };
        if (Application.Current.TryFindResource("AccentButtonStyle") is Style s) ok.Style = s;
        ok.Click += (_, _) =>
        {
            if (UserName.Length < 3) _err.Text = Loc.L("The name needs at least 3 characters.", "Der Name braucht mindestens 3 Zeichen.");
            else if (Password.Length < 8) _err.Text = Loc.L("The password needs at least 8 characters.", "Das Passwort braucht mindestens 8 Zeichen.");
            else DialogResult = true;
        };
        var cancel = new Button { Content = Loc.L("Cancel", "Abbrechen"), IsCancel = true, Padding = new Thickness(18, 6, 18, 6) };
        p.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 16, 0, 0), Children = { ok, cancel } });
        Content = p;
        Loaded += (_, _) => _name.Focus();
    }
}
