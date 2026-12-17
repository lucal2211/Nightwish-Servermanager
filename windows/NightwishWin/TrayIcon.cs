using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows;
using NightwishWin.Core;
using WF = System.Windows.Forms;

namespace NightwishWin;

/// <summary>Icon in the notification area: status at a glance, start/stop per server, and the crash messages.</summary>
public sealed class TrayIcon : IDisposable
{
    private readonly WF.NotifyIcon _icon;
    private readonly AppModel _model = AppModel.Shared;
    private Action? _balloonClick;

    public TrayIcon()
    {
        var stream = Application.GetResourceStream(new Uri("pack://application:,,,/Assets/app.ico"))?.Stream;
        _icon = new WF.NotifyIcon
        {
            Icon = stream is null ? SystemIcons.Application : new Icon(stream, WF.SystemInformation.SmallIconSize),
            Text = "Nightwish Servermanager",
            Visible = true,
            ContextMenuStrip = new WF.ContextMenuStrip(),
        };
        _icon.MouseClick += (_, e) => { if (e.Button == WF.MouseButtons.Left) ((App)Application.Current).ShowMain(); };
        _icon.BalloonTipClicked += (_, _) => { var a = _balloonClick; _balloonClick = null; (a ?? ((App)Application.Current).ShowMain)(); };
        _model.ServersChanged += Rebuild;
        Rebuild();
    }

    /// <summary>The first time the window is closed: tell where the app went.</summary>
    public void HintOnce()
    {
        if (_model.Settings.TrayHintShown) return;
        _model.Settings.TrayHintShown = true;
        _model.Settings.Save();
        Notify("Nightwish Servermanager", Loc.L("Still running in the notification area and watching your servers. Quit from the icon's menu.",
                                                "Läuft im Infobereich weiter und behält deine Server im Blick. Beenden über das Menü des Symbols."));
    }

    public void Notify(string title, string text, Action? onClick = null, bool warning = false)
    {
        _balloonClick = onClick;
        _icon.ShowBalloonTip(8000, title, text, warning ? WF.ToolTipIcon.Warning : WF.ToolTipIcon.Info);
    }

    private void Rebuild()
    {
        var menu = _icon.ContextMenuStrip!;
        menu.Items.Clear();
        var servers = _model.Servers;
        var online = servers.Count(s => s.Online);
        var players = servers.Sum(s => s.Players);
        var summary = _model.SignedIn
            ? Loc.L($"{online} of {servers.Count} servers online · {players} players", $"{online} von {servers.Count} Servern online · {players} Spieler")
            : Loc.L("Not signed in", "Nicht angemeldet");
        _icon.Text = Truncate("Nightwish Servermanager\n" + summary, 127);
        menu.Items.Add(new WF.ToolStripMenuItem(summary) { Enabled = false });
        menu.Items.Add(new WF.ToolStripSeparator());

        foreach (var game in _model.GamesShown)
        {
            var list = servers.Where(s => s.Game == game).ToList();
            if (list.Count == 0) continue;
            var gameItem = new WF.ToolStripMenuItem($"{Games.Short(game)}  ({list.Count(s => s.Online)}/{list.Count})");
            foreach (var s in list) gameItem.DropDownItems.Add(ServerItem(s));
            menu.Items.Add(gameItem);
        }
        if (servers.Count > 0) menu.Items.Add(new WF.ToolStripSeparator());

        menu.Items.Add(Item(Loc.L("Open Servermanager", "Servermanager öffnen"), () => ((App)Application.Current).ShowMain(), bold: true));
        menu.Items.Add(Item(Loc.L("Refresh", "Aktualisieren"), async () => await _model.Refresh()));
        menu.Items.Add(new WF.ToolStripSeparator());
        menu.Items.Add(Item(Loc.L("Quit", "Beenden"), () => ((App)Application.Current).Quit()));
    }

    private WF.ToolStripMenuItem ServerItem(GameServer s)
    {
        var dot = s.StatusKind switch { "ok" => "🟢", "busy" => "🟡", _ => "⚪" };
        var item = new WF.ToolStripMenuItem($"{dot}  {s.Name}   {(s.Online ? s.PlayersText : s.StatusText)}");
        var can = _model.Permissions.CanControl(s.Game);
        if (s.Online)
        {
            item.DropDownItems.Add(Item(Loc.L("Restart", "Neu starten"), () => _ = Act(s, "restart"), enabled: can));
            item.DropDownItems.Add(Item(Loc.L("Stop", "Stoppen"), () => _ = Act(s, "stop"), enabled: can));
        }
        else
        {
            item.DropDownItems.Add(Item(Loc.L("Start", "Starten"), () => _ = Act(s, "start"), enabled: can));
        }
        item.DropDownItems.Add(new WF.ToolStripSeparator());
        item.DropDownItems.Add(Item(Loc.L("Open", "Öffnen"), () => MainWindow.OpenServer(s.Id)));
        return item;
    }

    private async System.Threading.Tasks.Task Act(GameServer s, string action)
    {
        // with players online, stop and restart give them five minutes of warning, like in the web interface
        var warn = action != "start" && s.Players > 0 ? 5 : 0;
        var text = await _model.Control(s, action, warn);
        Notify(s.Name, text);
    }

    private static WF.ToolStripMenuItem Item(string text, Action click, bool enabled = true, bool bold = false)
    {
        var i = new WF.ToolStripMenuItem(text) { Enabled = enabled };
        if (bold) i.Font = new Font(i.Font, System.Drawing.FontStyle.Bold);
        i.Click += (_, _) => click();
        return i;
    }

    private static string Truncate(string s, int max) => s.Length <= max ? s : s[..max];

    public void Dispose()
    {
        _model.ServersChanged -= Rebuild;
        _icon.Visible = false;
        _icon.Dispose();
    }
}

/// <summary>Messages when a server the Servermanager keeps running goes down, and (optional) when players join.</summary>
public sealed class ServerWatcher
{
    private readonly AppModel _model;
    private readonly TrayIcon _tray;
    private Dictionary<string, GameServer>? _last;

    public ServerWatcher(AppModel model, TrayIcon tray)
    {
        _model = model;
        _tray = tray;
        model.ServersChanged += Check;
    }

    private void Check()
    {
        if (!_model.SignedIn || _model.LastError is not null) return;   // a failed refresh is not a crash
        var now = _model.Servers.ToDictionary(s => s.Id);
        if (_last is not null)
        {
            foreach (var s in now.Values)
            {
                if (!_last.TryGetValue(s.Id, out var before)) continue;
                if (before.Online && !s.Online && s.Wanted == "an" && !s.Maintenance && _model.Settings.NotifyServerDown)
                    _tray.Notify(Loc.L($"{s.Name} is down", $"{s.Name} ist ausgefallen"),
                                 Loc.L($"{Games.Short(s.Game)} server stopped unexpectedly. The Servermanager restarts it automatically.",
                                       $"{Games.Short(s.Game)}-Server wurde unerwartet beendet. Der Servermanager startet ihn automatisch neu."),
                                 () => MainWindow.OpenServer(s.Id), warning: true);
                else if (s.Online && s.Players > before.Players && before.Online && _model.Settings.NotifyPlayers)
                    _tray.Notify(s.Name, Loc.L($"{s.Players} players online now", $"Jetzt {s.Players} Spieler online"), () => MainWindow.OpenServer(s.Id));
            }
        }
        _last = now;
    }
}
