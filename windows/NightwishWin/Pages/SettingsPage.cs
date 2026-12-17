using System;
using System.Diagnostics;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>App settings, account and info, laid out like Windows Settings.</summary>
public sealed class SettingsPage : UserControl, IPage
{
    private readonly AppModel _model = AppModel.Shared;

    public string Title => Loc.L("Settings", "Einstellungen");
    public string Subtitle => "";
    public FrameworkElement? Toolbar => null;

    public SettingsPage()
    {
        var s = _model.Settings;
        var p = new StackPanel { MaxWidth = 900, HorizontalAlignment = HorizontalAlignment.Stretch };

        p.Children.Add(Ui.Section(Loc.L("App", "App")));
        p.Children.Add(Ui.SettingRow(Loc.L("Start with Windows", "Mit Windows starten"),
                                     Loc.L("Starts in the notification area and watches your servers.", "Startet im Infobereich und behält deine Server im Blick."),
                                     Toggle(Settings.Autostart, v => Settings.Autostart = v), ""));
        p.Children.Add(Ui.SettingRow(Loc.L("Keep running when closed", "Beim Schließen weiterlaufen"),
                                     Loc.L("Closing the window keeps the icon in the notification area.", "Das Schließen des Fensters lässt das Symbol im Infobereich."),
                                     Toggle(s.CloseToTray, v => { s.CloseToTray = v; s.Save(); }), ""));
        var theme = new ComboBox { Width = 180 };
        foreach (var (id, t) in new[] { ("system", Loc.L("Use Windows setting", "Wie Windows")), ("light", Loc.L("Light", "Hell")), ("dark", Loc.L("Dark", "Dunkel")) })
            theme.Items.Add(new ComboBoxItem { Content = t, Tag = id, IsSelected = s.Theme == id });
        theme.SelectionChanged += (_, _) => { s.Theme = (string)((ComboBoxItem)theme.SelectedItem).Tag; s.Save(); App.ApplyTheme(s.Theme); };
        p.Children.Add(Ui.SettingRow(Loc.L("Appearance", "Darstellung"), null, theme, ""));
        var lang = new ComboBox { Width = 180 };
        foreach (var (id, t) in new[] { ("auto", Loc.L("Like the web interface", "Wie im Webinterface")), ("de", "Deutsch"), ("en", "English") })
            lang.Items.Add(new ComboBoxItem { Content = t, Tag = id, IsSelected = s.Language == id });
        lang.SelectionChanged += (_, _) =>
        {
            s.Language = (string)((ComboBoxItem)lang.SelectedItem).Tag;
            s.Save();
            Ui.Message(Loc.L("The language changes after a restart of the app.", "Die Sprache ändert sich nach einem Neustart der App."));
        };
        p.Children.Add(Ui.SettingRow(Loc.L("Language", "Sprache"), null, lang, ""));

        p.Children.Add(Ui.Section(Loc.L("Notifications", "Mitteilungen")));
        p.Children.Add(Ui.SettingRow(Loc.L("Server is down", "Server ausgefallen"),
                                     Loc.L("When a server that should run stops unexpectedly.", "Wenn ein Server, der laufen soll, unerwartet beendet wird."),
                                     Toggle(s.NotifyServerDown, v => { s.NotifyServerDown = v; s.Save(); }), ""));
        p.Children.Add(Ui.SettingRow(Loc.L("Players join", "Spieler kommen dazu"),
                                     Loc.L("When the number of players on a server goes up.", "Wenn die Spielerzahl auf einem Server steigt."),
                                     Toggle(s.NotifyPlayers, v => { s.NotifyPlayers = v; s.Save(); }), ""));

        p.Children.Add(Ui.Section(Loc.L("Account", "Konto")));
        p.Children.Add(Ui.SettingRow(_model.Me, (_model.Api?.BaseUri.ToString() ?? "") + " · " + (_model.Permissions.IsAdmin ? "Admin" : Loc.L("User", "Benutzer")),
                                     Ui.Button(Loc.L("Open web interface", "Webinterface öffnen"), () => { Open(_model.Api?.BaseUri.ToString()); return Task.CompletedTask; }, ""), ""));
        p.Children.Add(Ui.SettingRow(Loc.L("Password", "Passwort"), Loc.L("Change the password of your account.", "Ändere das Passwort deines Kontos."),
                                     Ui.Button(Loc.L("Change …", "Ändern …"), ChangePassword), ""));
        p.Children.Add(Ui.SettingRow(Loc.L("Sign out", "Abmelden"), Loc.L("Removes the stored password from this PC.", "Entfernt das gespeicherte Passwort von diesem PC."),
                                     Ui.Button(Loc.L("Sign out", "Abmelden"), async () =>
                                     {
                                         if (Ui.Confirm(Loc.L("Sign out?", "Abmelden?"))) await _model.SignOut();
                                     }), ""));

        p.Children.Add(Ui.Section(Loc.L("About", "Info")));
        var b = _model.Backend;
        p.Children.Add(Ui.SettingRow("Nightwish Servermanager " + Loc.L("for Windows", "für Windows"),
                                     Loc.L($"App {AppInfo.Version} · Servermanager {(b.Version.Length > 0 ? b.Version : "?")} · {(b.Pro ? "Pro" : "Free")}",
                                           $"App {AppInfo.Version} · Servermanager {(b.Version.Length > 0 ? b.Version : "?")} · {(b.Pro ? "Pro" : "Free")}"),
                                     Ui.Button("GitHub", () => { Open("https://github.com/lucal2211/Nightwish-Servermanager"); return Task.CompletedTask; }, ""), ""));
        p.Children.Add(Ui.SettingRow(Loc.L("Keyboard shortcuts", "Tastenkürzel"),
                                     Loc.L("F5 refresh · Ctrl+1–9 pages · Alt+← back · Ctrl+, settings", "F5 aktualisieren · Strg+1–9 Seiten · Alt+← zurück · Strg+, Einstellungen"),
                                     new TextBlock(), ""));
        Content = Ui.Scroll(p);
    }

    public void ServersChanged() { }
    public void Leave() { }

    private static CheckBox Toggle(bool value, Action<bool> set)
    {
        // a ToggleButton styled as switch is not part of WPF's Fluent theme; a check box reads clearly
        var c = new CheckBox { IsChecked = value, Content = value ? Loc.L("On", "An") : Loc.L("Off", "Aus"), MinWidth = 70 };
        c.Click += (_, _) => { set(c.IsChecked == true); c.Content = c.IsChecked == true ? Loc.L("On", "An") : Loc.L("Off", "Aus"); };
        return c;
    }

    private static void Open(string? url)
    {
        if (string.IsNullOrEmpty(url)) return;
        Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
    }

    private async Task ChangePassword()
    {
        var pw = PasswordDialog.Ask(Loc.L("New password", "Neues Passwort"));
        if (pw is null) return;
        var old = Credentials.Load(_model.Settings.ServerUrl, _model.Settings.UserName) ?? "";
        try
        {
            var r = await _model.Post("api/passwort", new() { ["alt"] = old, ["neu"] = pw });
            Credentials.Save(_model.Settings.ServerUrl, _model.Settings.UserName, pw);
            Ui.Message(J.ResultText(r));
        }
        catch (Exception e) { Ui.Message(AppModel.Message(e)); }
    }
}
