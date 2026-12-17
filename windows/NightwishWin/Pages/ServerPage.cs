using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>One server: overview with actions, players, console, backups and logs (tabs depend on game and rights).</summary>
public sealed class ServerPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly string _id;
    private readonly TabControl _tabs = new() { Margin = new Thickness(0, 4, 0, 0) };
    private readonly StackPanel _toolbar = new() { Orientation = Orientation.Horizontal };
    private readonly StackPanel _overview = new();
    private readonly List<ITab> _tabPages = [];
    private GameServer _s;

    private interface ITab
    {
        void Show();
        void Hide();
    }

    public string Title => _s.Name;
    public string Subtitle => $"{Games.Title(_s.Game)} · {_s.StatusText}" + (_s.Online ? " · " + Loc.L($"{_s.PlayersText} players", $"{_s.PlayersText} Spieler") : "");
    public FrameworkElement? Toolbar => _toolbar;

    public ServerPage(string id)
    {
        _id = id;
        _s = _model.Server(id)!;
        var caps = GameCapabilities.Of(_s.Game);
        var p = _model.Permissions;

        AddTab(Loc.L("Overview", "Übersicht"), Ui.Scroll(_overview), null);
        if (caps.Players && p.CanSeePlayers(_s.Game)) { var t = new PlayersTab(this); AddTab(Loc.L("Players", "Spieler"), t, t); }
        if (!_s.IsArk && _model.Backend.Features.Contains("spielverlauf")) AddTab(Loc.L("History", "Verlauf"), new GameHistoryPanel(_s), null);
        if (caps.Console && p.CanManage(_s.Game)) { var t = new ConsoleTab(this); AddTab(Loc.L("Console", "Konsole"), t, t); }
        if (p.CanManage(_s.Game)) { var t = new BackupsTab(this); AddTab(Loc.L("Backups", "Backups"), t, t); }
        if (p.CanManage(_s.Game)) { var t = new LogsTab(this); AddTab(Loc.L("Logs", "Logs"), t, t); }
        _tabs.SelectionChanged += (_, e) =>
        {
            if (e.Source != _tabs) return;
            foreach (var t in _tabPages) t.Hide();
            if (_tabs.SelectedItem is TabItem { Tag: ITab tab }) tab.Show();
        };
        Content = _tabs;
        Render();
    }

    private void AddTab(string header, UIElement content, ITab? tab)
    {
        _tabs.Items.Add(new TabItem { Header = header, Content = content, Tag = tab });
        if (tab is not null) _tabPages.Add(tab);
    }

    public void SelectTab(string name)
    {
        foreach (TabItem t in _tabs.Items)
            if (string.Equals((string)t.Header, name, StringComparison.OrdinalIgnoreCase) || t.Tag?.GetType().Name.StartsWith(name, StringComparison.OrdinalIgnoreCase) == true)
                _tabs.SelectedItem = t;
    }

    public void ServersChanged()
    {
        if (_model.Server(_id) is GameServer s) { _s = s; Render(); }
    }

    public void Leave()
    {
        foreach (var t in _tabPages) t.Hide();
    }

    // ---------- Overview ----------

    private void Render()
    {
        _toolbar.Children.Clear();
        var can = _model.Permissions.CanControl(_s.Game);
        if (can)
        {
            if (_s.Online)
            {
                _toolbar.Children.Add(Ui.Button(Loc.L("Restart", "Neu starten"), () => Control("restart"), "\uE72C"));
                _toolbar.Children.Add(Ui.Button(Loc.L("Stop", "Stoppen"), () => Control("stop"), "\uE71A"));
            }
            else
            {
                _toolbar.Children.Add(Ui.Button(Loc.L("Start", "Starten"), () => Control("start"), "\uE768", accent: true));
            }
        }

        _overview.Children.Clear();
        _overview.Children.Add(Ui.Section(Loc.L("Status", "Status")));
        Info("\uE7FC", Loc.L("Game", "Spiel"), Games.Title(_s.Game));
        Info("\uE9D9", Loc.L("State", "Zustand"), _s.StatusText, _s.StatusKind);
        if (_s.Maintenance) Info("\uE90F", Loc.L("Maintenance mode", "Wartungsmodus"), Loc.L("On: crash restart, hang detection and RAM restart pause", "An: Absturz-Neustart, H\u00E4nger-Erkennung und RAM-Neustart pausieren"), "busy");
        if (_s.Online) Info("\uE716", Loc.L("Players", "Spieler"), _s.PlayersText);
        if (_s.Detail.Length > 0) Info("\uE707", _s.IsArk ? Loc.L("Map · Port", "Karte · Port") : Loc.L("Details · Port", "Details · Port"), _s.Detail);
        if (_s.Version.Length > 0) Info("\uE946", "Version", _s.Version + (_s.UpdateStatus == "update" ? Loc.L("  ·  update available", "  ·  Update verfügbar") : _s.UpdateStatus == "neustart" ? Loc.L("  ·  update installed, restart needed", "  ·  Update installiert, Neustart nötig") : ""));
        if (_s.Online && _s.Since is DateTime since) Info("\uE823", Loc.L("Running for", "Läuft seit"), $"{Format.Uptime(since)}  ({since.ToString("g", Loc.Culture)})");
        if (_s.Online && _s.RamGB is double ram) Info("\uE964", Loc.L("Load", "Last"), $"CPU {_s.Cpu ?? 0:0} % · RAM {ram:0.#} GB");
        if (_s.Wanted.Length > 0)
            Info("\uE9F5", Loc.L("Kept by the Servermanager", "Vom Servermanager gehalten"),
                 _s.Wanted == "an" ? Loc.L("Running (restarted after a crash)", "An (wird nach Absturz neu gestartet)") : Loc.L("Off", "Aus"));

        if (!can) return;
        _overview.Children.Add(Ui.Section(Loc.L("Actions", "Aktionen")));
        if (_s.IsArk)
        {
            Action("\uE74E", Loc.L("Save world", "Welt speichern"), Loc.L("Saves the world now.", "Speichert die Welt sofort."), "saveworld", needsOnline: true);
            Action("\uE8F1", Loc.L("Back up now", "Jetzt sichern"), Loc.L("Copies the save game to the backup folder.", "Kopiert den Spielstand in den Backup-Ordner."), "backup");
            Action("\uE896", Loc.L("Update", "Aktualisieren"), Loc.L("Downloads the newest server version with SteamCMD (warns players 10 min before).", "Lädt die neueste Serverversion über SteamCMD (warnt Spieler 10 min vorher)."), "update", warn: 10);
            Action("\uE721", Loc.L("Check for updates", "Nach Updates suchen"), Loc.L("Compares the installed version with Steam.", "Vergleicht die installierte Version mit Steam."), "updatecheck");
            Action("\uE74D", Loc.L("Destroy wild dinos", "Wilde Dinos entfernen"), Loc.L("Removes all wild dinos; they respawn fresh.", "Entfernt alle wilden Dinos, sie spawnen neu."), "destroy", needsOnline: true, confirm: true);
            Action("\uE711", Loc.L("Kill process", "Prozess beenden"), Loc.L("Ends the server immediately without saving. Only when it hangs.", "Beendet den Server sofort ohne Speichern. Nur wenn er hängt."), "kill", needsOnline: true, confirm: true);
        }
        else
        {
            Action("\uE74E", Loc.L("Save world", "Welt speichern"), Loc.L("Saves the world now.", "Speichert die Welt sofort."), "save", needsOnline: true);
            Action("\uE8F1", Loc.L("Back up now", "Jetzt sichern"), Loc.L("Copies the world to the backup folder.", "Kopiert die Welt in den Backup-Ordner."), "backup");
            Action("\uE896", Loc.L("Update", "Aktualisieren"), Loc.L("Installs the newest server version.", "Installiert die neueste Serverversion."), "update");
            Action("\uE711", Loc.L("Kill process", "Prozess beenden"), Loc.L("Ends the server immediately without saving. Only when it hangs.", "Beendet den Server sofort ohne Speichern. Nur wenn er hängt."), "kill", needsOnline: true, confirm: true);
        }
        MainWindow.Current?.UpdateHeader();
    }

    private void Info(string glyph, string title, string value, string? dot = null)
    {
        var v = new StackPanel { Orientation = Orientation.Horizontal };
        if (dot is not null) { var d = Ui.Dot(dot, 9); d.Margin = new Thickness(0, 0, 8, 0); v.Children.Add(d); }
        v.Children.Add(new TextBlock { Text = value, Style = Ui.Res("Caption"), FontSize = 14, VerticalAlignment = VerticalAlignment.Center });
        _overview.Children.Add(Ui.SettingRow(title, null, v, glyph));
    }

    private void Action(string glyph, string title, string description, string action, bool needsOnline = false, bool confirm = false, int warn = 0)
    {
        var b = Ui.Button(title, async () =>
        {
            if (confirm && !Ui.Confirm($"{title}: {_s.Name}?")) return;
            int minutes = warn;
            if (warn > 0 && _s.Players > 0 && Ui.AskWarnMinutes(_s.Name, title, _s.Players) is int m) minutes = m;
            else if (warn > 0 && _s.Players == 0) minutes = 0;
            Ui.Message(await _model.Control(_s, action, minutes), _s.Name);
        });
        b.IsEnabled = !needsOnline || _s.Online;
        b.MinWidth = 150;
        _overview.Children.Add(Ui.SettingRow(title, description, b, glyph));
    }

    private async Task Control(string action)
    {
        if (action != "start")
        {
            var label = action == "stop" ? Loc.L("Stop", "Stoppen") : Loc.L("Restart", "Neu starten");
            if (Ui.AskWarnMinutes(_s.Name, label, _s.Players) is not int m) return;
            Ui.Message(await _model.Control(_s, action, m), _s.Name);
        }
        else Ui.Message(await _model.Control(_s, action), _s.Name);
    }

    // ---------- Players ----------

    private sealed class PlayersTab : DockPanel, ITab
    {
        private readonly ServerPage _page;
        private readonly ListView _list = new() { BorderThickness = new Thickness(0), Background = Brushes.Transparent };
        private readonly TextBox _chat = new();
        private readonly TextBlock _info = new() { Style = Ui.Res("Caption"), Margin = new Thickness(0, 0, 0, 8) };
        private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromSeconds(15) };
        private AppModel M => _page._model;
        private GameServer S => _page._s;

        public PlayersTab(ServerPage page)
        {
            _page = page;
            Margin = new Thickness(0, 12, 0, 0);
            var caps = GameCapabilities.Of(S.Game);
            if (caps.Message && M.Permissions.CanMessage(S.Game))
            {
                var bar = new DockPanel { Margin = new Thickness(0, 0, 0, 12) };
                var send = Ui.Button(Loc.L("Send to all", "An alle senden"), SendChat, "\uE724");
                DockPanel.SetDock(send, Dock.Right);
                bar.Children.Add(send);
                _chat.KeyDown += async (_, e) => { if (e.Key == Key.Enter) await SendChat(); };
                _chat.ToolTip = Loc.L("Message to all players in the game", "Nachricht an alle Spieler im Spiel");
                bar.Children.Add(_chat);
                SetDock(bar, Dock.Top);
                Children.Add(bar);
            }
            SetDock(_info, Dock.Top);
            Children.Add(_info);
            Children.Add(_list);
            _timer.Tick += async (_, _) => await Load();
        }

        public async void Show() { _timer.Start(); await Load(); }
        public void Hide() => _timer.Stop();

        private async Task SendChat()
        {
            var t = _chat.Text.Trim();
            if (t.Length == 0) return;
            var text = S.IsArk ? await M.Send("api/nachricht", new() { ["server"] = S.Key, ["text"] = t })
                               : await M.Send("api/spiel/steuerung", new() { ["id"] = S.Key, ["aktion"] = "nachricht", ["text"] = t });
            _chat.Clear();
            _info.Text = text;
        }

        private async Task Load()
        {
            try
            {
                var rows = new List<(string Name, string Detail, string Key)>();
                if (M.Demo)
                {
                    rows = S.Online ? Enumerable.Range(0, S.Players).Select(i => (new[] { "Shira", "Kiro", "Mala", "Tobi", "Rex", "Nova", "Juna" }[i % 7], Loc.L($"online for {20 + i * 13} min", $"seit {20 + i * 13} min online"), "")).ToList() : [];
                }
                else if (S.IsArk)
                {
                    var r = await M.Get("api/arkspieler?server=" + J.Q(S.Key));
                    foreach (var o in J.Objects(r["online"]))
                    {
                        var since = Format.Uptime(J.Date(o["seit"]));
                        rows.Add((J.Str(o["name"]), since.Length > 0 ? Loc.L($"online for {since}", $"seit {since} online") : "", J.Str(o["id"])));
                    }
                }
                else if (S.Game == "minecraft")
                {
                    var r = await M.Get("api/spiel/spieler?id=" + J.Q(S.Key));
                    rows.AddRange(J.Strings(r["online"]).Select(n => (n, "", n)));
                }
                else
                {
                    var r = await M.Get("api/spiel/spieler?id=" + J.Q(S.Key));
                    foreach (var o in J.Objects(r["online"]))
                    {
                        var d = new List<string>();
                        if (J.Str(o["level"]) is { Length: > 0 } l) d.Add("Level " + l);
                        if (J.Str(o["ping"]) is { Length: > 0 } pg) d.Add($"Ping {pg} ms");
                        rows.Add((J.Str(o["name"]), string.Join(" · ", d), J.Str(o["userId"])));
                    }
                }
                _list.Items.Clear();
                foreach (var (name, detail, key) in rows) _list.Items.Add(PlayerRow(name, detail, key));
                _info.Text = rows.Count == 0 ? (S.Online ? Loc.L("Nobody is online.", "Niemand ist online.") : Loc.L("The server is off.", "Der Server ist aus."))
                                             : Loc.L($"{rows.Count} online", $"{rows.Count} online");
            }
            catch (Exception e) { _info.Text = AppModel.Message(e); }
        }

        private UIElement PlayerRow(string name, string detail, string key)
        {
            var d = new DockPanel { Margin = new Thickness(0, 4, 0, 4) };
            var caps = GameCapabilities.Of(S.Game);
            if (M.Permissions.CanControl(S.Game) && key.Length > 0)
            {
                var actions = new StackPanel { Orientation = Orientation.Horizontal };
                if (caps.Kick) actions.Children.Add(Ui.Button(Loc.L("Kick", "Kicken"), () => Act("kick", key, name)));
                if (caps.Ban) actions.Children.Add(Ui.Button(Loc.L("Ban", "Bannen"), () => Act("ban", key, name)));
                SetDock(actions, Dock.Right);
                d.Children.Add(actions);
            }
            var initial = new Border { Width = 30, Height = 30, CornerRadius = new CornerRadius(15), Background = new SolidColorBrush(Color.FromArgb(60, 0xE8, 0xB6, 0x40)), Margin = new Thickness(0, 0, 12, 0) };
            initial.Child = new TextBlock { Text = name.Length > 0 ? name[..1].ToUpperInvariant() : "?", HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, FontWeight = FontWeights.SemiBold };
            d.Children.Add(initial);
            var t = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            t.Children.Add(Ui.Text(name, 14, bold: true));
            if (detail.Length > 0) t.Children.Add(Ui.Caption(detail));
            d.Children.Add(t);
            return d;
        }

        private async Task Act(string action, string key, string name)
        {
            if (!Ui.Confirm(action == "ban" ? Loc.L($"Ban {name}?", $"{name} bannen?") : Loc.L($"Kick {name}?", $"{name} kicken?"))) return;
            string text = S.Game switch
            {
                "ark" => await M.Send("api/arkspieler", new() { ["server"] = S.Key, ["aktion"] = action, ["userId"] = key }),
                "minecraft" => await M.Send("api/spiel/spieler", new() { ["id"] = S.Key, ["aktion"] = action, ["name"] = key }),
                _ => await M.Send("api/spiel/spieler", new() { ["id"] = S.Key, ["aktion"] = action, ["userId"] = key }),
            };
            _info.Text = $"{name}: {text}";
            await Load();
        }
    }

    // ---------- Console ----------

    private sealed class ConsoleTab : DockPanel, ITab
    {
        private readonly ServerPage _page;
        private readonly TextBox _out = Ui.Mono();
        private readonly TextBox _cmd = new() { FontFamily = new FontFamily("Cascadia Mono, Consolas") };
        private readonly CheckBox _pause = new() { Content = Loc.L("Pause", "Anhalten"), Margin = new Thickness(12, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
        private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromSeconds(3) };
        private readonly List<string> _answers = [];
        private readonly List<string> _history = [];
        private int _historyPos;
        private List<string> _lines = [];
        private AppModel M => _page._model;
        private GameServer S => _page._s;

        public ConsoleTab(ServerPage page)
        {
            _page = page;
            Margin = new Thickness(0, 12, 0, 0);
            if (GameCapabilities.Of(S.Game).Command)
            {
                var bar = new DockPanel { Margin = new Thickness(0, 8, 0, 0) };
                SetDock(bar, Dock.Bottom);
                var send = Ui.Button(Loc.L("Send", "Senden"), SendCommand, "\uE724");
                DockPanel.SetDock(send, Dock.Right);
                DockPanel.SetDock(_pause, Dock.Right);
                bar.Children.Add(_pause);
                bar.Children.Add(send);
                _cmd.ToolTip = S.IsArk ? Loc.L("RCON command, e.g. ListPlayers or Broadcast Hello", "RCON-Befehl, z. B. ListPlayers oder Broadcast Hallo")
                                       : Loc.L("Server command", "Server-Befehl");
                _cmd.PreviewKeyDown += async (_, e) =>
                {
                    if (e.Key == Key.Enter) { e.Handled = true; await SendCommand(); }
                    else if (e.Key == Key.Up && _history.Count > 0) { _historyPos = Math.Max(0, _historyPos - 1); _cmd.Text = _history[_historyPos]; _cmd.CaretIndex = _cmd.Text.Length; e.Handled = true; }
                    else if (e.Key == Key.Down && _history.Count > 0) { _historyPos = Math.Min(_history.Count, _historyPos + 1); _cmd.Text = _historyPos < _history.Count ? _history[_historyPos] : ""; _cmd.CaretIndex = _cmd.Text.Length; e.Handled = true; }
                };
                bar.Children.Add(_cmd);
                Children.Add(bar);
            }
            Children.Add(_out);
            _timer.Tick += async (_, _) => { if (_pause.IsChecked != true) await Load(); };
        }

        public async void Show() { _timer.Start(); await Load(); }
        public void Hide() => _timer.Stop();

        private async Task Load()
        {
            try
            {
                _lines = M.Demo ? DemoConsole(S) : J.Strings(S.IsArk ? (await M.Get($"api/serverlog?server={J.Q(S.Key)}&art=server"))["zeilen"]
                                                                       : (await M.Get("api/spiel/konsole?id=" + J.Q(S.Key)))["zeilen"]);
                Show(_lines);
            }
            catch (Exception e) { _out.Text = AppModel.Message(e); }
        }

        private void Show(List<string> lines)
        {
            var atEnd = _out.VerticalOffset + _out.ViewportHeight >= _out.ExtentHeight - 4;
            _out.Text = string.Join(Environment.NewLine, lines.Concat(_answers));
            if (atEnd) _out.ScrollToEnd();
        }

        private async Task SendCommand()
        {
            var c = _cmd.Text.Trim();
            if (c.Length == 0) return;
            _history.Remove(c);
            _history.Add(c);
            _historyPos = _history.Count;
            _cmd.Clear();
            try
            {
                var r = M.Demo ? new JsonObject { ["antwort"] = "Demo" }
                       : await M.Post(S.IsArk ? "api/arkbefehl" : "api/spiel/befehl", new() { [S.IsArk ? "server" : "id"] = S.Key, ["befehl"] = c });
                var a = J.Str(r["antwort"]).Trim();
                _answers.Add("> " + c);
                _answers.AddRange(a.Length == 0 ? [Loc.L("(no answer)", "(keine Antwort)")] : a.Split('\n').Select(l => l.TrimEnd('\r')));
            }
            catch (Exception e)
            {
                _answers.Add("> " + c);
                _answers.Add("! " + AppModel.Message(e));
            }
            Show(_lines);
            _out.ScrollToEnd();
        }

        private static List<string> DemoConsole(GameServer s) =>
        [
            "[2026.12.16-21.04.11:233][  0]Log file open, 12/16/26 22:04:11",
            "[2026.12.16-21.04.18:812][  0]Primal Data Cache: loaded",
            $"[2026.12.16-21.05.02:120][  0]Server: \"{s.Name}\" has successfully started!",
            "[2026.12.16-21.05.02:121][  0]Commandline: TheIsland_WP?listen -port=7777 -RCONEnabled -servergamelog",
            "[2026.12.16-21.05.03:004][  0]Full Startup: 51.28 seconds",
            "[2026.12.16-21.12.44:901][412]Shira joined this ARK!",
            "[2026.12.16-21.20.13:557][930]Kiro joined this ARK!",
            "[2026.12.16-21.30.00:002][1504]Saving world …",
            "[2026.12.16-21.30.02:418][1506]World saved in 2.4 s",
        ];
    }

    // ---------- Backups ----------

    private sealed class BackupsTab : DockPanel, ITab
    {
        private readonly ServerPage _page;
        private readonly ListView _list = new() { BorderThickness = new Thickness(0), Background = Brushes.Transparent };
        private readonly TextBlock _info = new() { Style = Ui.Res("Caption"), Margin = new Thickness(0, 0, 0, 8), TextTrimming = TextTrimming.CharacterEllipsis };
        private readonly ComboBox _kind = new() { Width = 170 };
        private bool _loaded;
        private AppModel M => _page._model;
        private GameServer S => _page._s;
        private string Kind => _kind.SelectedItem is ComboBoxItem { Tag: string k } ? k : "welt";

        public BackupsTab(ServerPage page)
        {
            _page = page;
            Margin = new Thickness(0, 12, 0, 0);
            var bar = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 10) };
            if (S.IsArk)
            {
                _kind.Items.Add(new ComboBoxItem { Content = Loc.L("World", "Welt"), Tag = "welt" });
                _kind.Items.Add(new ComboBoxItem { Content = Loc.L("Configuration", "Konfiguration"), Tag = "config" });
                _kind.Items.Add(new ComboBoxItem { Content = Loc.L("Player profiles", "Spielerprofile"), Tag = "profil" });
                _kind.SelectedIndex = 0;
                _kind.SelectionChanged += async (_, _) => await Load();
                bar.Children.Add(_kind);
            }
            var create = Ui.Button(Loc.L("Back up now", "Jetzt sichern"), Create, "\uE8F1", accent: true);
            create.Margin = new Thickness(S.IsArk ? 8 : 0, 0, 0, 0);
            bar.Children.Add(create);
            bar.Children.Add(Ui.Button(Loc.L("Refresh", "Aktualisieren"), Load, "\uE72C"));
            SetDock(bar, Dock.Top);
            Children.Add(bar);
            SetDock(_info, Dock.Top);
            Children.Add(_info);
            Children.Add(_list);
        }

        public async void Show() { if (!_loaded) { _loaded = true; await Load(); } }
        public void Hide() { }

        private async Task Load()
        {
            try
            {
                JsonNode r = M.Demo ? DemoBackups() : S.IsArk ? await M.Get($"api/backups?server={J.Q(S.Key)}&art={Kind}") : await M.Get("api/spiel/backups?id=" + J.Q(S.Key));
                _info.Text = J.Str(r["ordner"]) is { Length: > 0 } f ? Loc.L("Folder: ", "Ordner: ") + f : "";
                _list.Items.Clear();
                var entries = J.Objects(r["liste"]);
                foreach (var o in entries) _list.Items.Add(BackupRow(o));
                if (entries.Count == 0) _info.Text += (_info.Text.Length > 0 ? " · " : "") + Loc.L("No backups yet.", "Noch keine Backups.");
            }
            catch (Exception e) { _info.Text = AppModel.Message(e); }
        }

        private UIElement BackupRow(JsonObject o)
        {
            var name = J.Str(o["name"]);
            string size = J.Dbl(o["gb"]) is double gb ? $"{gb:0.00} GB" : J.Dbl(o["mb"]) is double mb ? (mb >= 1024 ? $"{mb / 1024:0.00} GB" : $"{mb:0.0} MB") : "";
            var when = J.Date(o["zeit"]);
            var d = new DockPanel { Margin = new Thickness(0, 4, 0, 4) };
            var actions = new StackPanel { Orientation = Orientation.Horizontal };
            actions.Children.Add(Ui.Button(Loc.L("Restore", "Einspielen"), () => Run("wiederherstellen", name, Loc.L($"Restore {name}? The server must be stopped; the current state is kept as a copy.", $"{name} einspielen? Der Server muss gestoppt sein; der aktuelle Stand wird vorher kopiert."))));
            actions.Children.Add(Ui.Button("", () => Run("loeschen", name, Loc.L($"Delete {name}?", $"{name} löschen?")), "\uE74D"));
            SetDock(actions, Dock.Right);
            d.Children.Add(actions);
            d.Children.Add(new TextBlock { Text = "\uE8B7", Style = Ui.Res("Icon"), Margin = new Thickness(0, 0, 12, 0) });
            var t = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            t.Children.Add(Ui.Text(when is DateTime w ? w.ToString(Loc.German ? "dd.MM.yyyy HH:mm" : "MMM d, yyyy HH:mm") : name, 14, bold: true));
            t.Children.Add(Ui.Caption(string.Join(" · ", new[] { name, size, J.Str(o["spieler"]), J.Str(o["status"]) }.Where(x => x.Length > 0))));
            d.Children.Add(t);
            return d;
        }

        private async Task Create()
        {
            var action = S.IsArk && Kind == "config" ? "configbackup" : "backup";
            Ui.Message(await M.Control(S, action), S.Name);
            await Task.Delay(2500);
            await Load();
        }

        private async Task Run(string action, string file, string question)
        {
            if (!Ui.Confirm(question)) return;
            var text = S.IsArk ? await M.Send("api/backups", new() { ["server"] = S.Key, ["art"] = Kind, ["datei"] = file, ["aktion"] = action })
                               : await M.Send("api/spiel/backups", new() { ["id"] = S.Key, ["datei"] = file, ["aktion"] = action });
            Ui.Message(text, S.Name);
            await Load();
        }

        private static JsonNode DemoBackups()
        {
            var a = new JsonArray();
            for (var i = 0; i < 8; i++)
            {
                var t = DateTime.Now.AddMinutes(-60 * i - 7);
                a.Add(new JsonObject { ["name"] = $"TheIsland_WP_{t:yyyyMMddHHmmss}.zip", ["zeit"] = t.ToString("s"), ["mb"] = 412.6 - i * 3 });
            }
            return new JsonObject { ["ordner"] = @"F:\Ark Server\TheIsland", ["liste"] = a };
        }
    }

    // ---------- Logs ----------

    private sealed class LogsTab : DockPanel, ITab
    {
        private readonly ServerPage _page;
        private readonly ComboBox _kind = new() { Width = 240 };
        private readonly TextBox _out = Ui.Mono();
        private readonly TextBox _filter = new() { Width = 200, Margin = new Thickness(8, 0, 0, 0) };
        private List<string> _lines = [];
        private bool _loaded;
        private AppModel M => _page._model;
        private GameServer S => _page._s;

        public LogsTab(ServerPage page)
        {
            _page = page;
            Margin = new Thickness(0, 12, 0, 0);
            var bar = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 10) };
            bar.Children.Add(_kind);
            _filter.ToolTip = Loc.L("Filter lines", "Zeilen filtern");
            _filter.TextChanged += (_, _) => Render();
            bar.Children.Add(_filter);
            bar.Children.Add(Ui.Button(Loc.L("Refresh", "Aktualisieren"), LoadLines, "\uE72C"));
            SetDock(bar, Dock.Top);
            Children.Add(bar);
            Children.Add(_out);
            _kind.SelectionChanged += async (_, _) => await LoadLines();
        }

        public async void Show()
        {
            if (_loaded) return;
            _loaded = true;
            await LoadKinds();
        }

        public void Hide() { }

        private async Task LoadKinds()
        {
            var kinds = new List<(string Id, string Title)>();
            if (S.IsArk || M.Demo)
            {
                kinds.Add(("monitor", Loc.L("Servermanager (this server)", "Servermanager (dieser Server)")));
                kinds.Add(("server", "ShooterGame.log"));
                if (M.Permissions.CanSeePlayers(S.Game)) kinds.Add(("gamelog", Loc.L("Game log (chat, joins)", "Game-Log (Chat, Beitritte)")));
                kinds.Add(("steamcmd", "SteamCMD"));
                kinds.Add(("absturz", Loc.L("Last crash", "Letzter Absturz")));
            }
            else
            {
                try
                {
                    var r = await M.Get("api/spiel/logs?id=" + J.Q(S.Key));
                    var order = new[] { "konsole", "vorher", "servermanager", "update", "absturz" };
                    if (r["arten"] is JsonObject a)
                        kinds.AddRange(a.Select(kv => (kv.Key, J.Str(kv.Value))).OrderBy(k => Array.IndexOf(order, k.Key) is var i && i < 0 ? 99 : i));
                }
                catch (Exception e) { _out.Text = AppModel.Message(e); }
            }
            foreach (var (id, title) in kinds) _kind.Items.Add(new ComboBoxItem { Content = title, Tag = id });
            if (_kind.Items.Count > 0) _kind.SelectedIndex = 0;
        }

        private async Task LoadLines()
        {
            if (_kind.SelectedItem is not ComboBoxItem { Tag: string kind }) return;
            try
            {
                if (M.Demo) { _lines = ["16.12.2026 21:05:02  TheIsland gestartet (Autostart nach Root-Neustart)", "16.12.2026 21:30:02  Backup TheIsland_WP_20261216213000.zip (412 MB)", "16.12.2026 22:00:01  Update-Prüfung: aktuell (Build 27120417)"]; Render(); return; }
                JsonNode r = S.IsArk
                    ? (kind == "gamelog" ? await M.Get("api/gamelog?server=" + J.Q(S.Key)) : await M.Get($"api/serverlog?server={J.Q(S.Key)}&art={kind}"))
                    : await M.Get($"api/spiel/logs?id={J.Q(S.Key)}&art={J.Q(kind)}");
                _lines = J.Strings(r["zeilen"]);
                Render();
                _out.ScrollToEnd();
            }
            catch (Exception e) { _out.Text = AppModel.Message(e); }
        }

        private void Render()
        {
            var f = _filter.Text.Trim();
            _out.Text = string.Join(Environment.NewLine, f.Length == 0 ? _lines : _lines.Where(l => l.Contains(f, StringComparison.OrdinalIgnoreCase)));
        }
    }
}
