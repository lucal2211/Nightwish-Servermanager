using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using NightwishWin.Core;
using NightwishWin.Pages;

namespace NightwishWin;

/// <summary>A page in the content area. Pages get the new server list after every refresh.</summary>
public interface IPage
{
    string Title { get; }
    string Subtitle { get; }
    FrameworkElement? Toolbar { get; }
    void ServersChanged();
    void Leave();
}

public partial class MainWindow : Window
{
    private readonly AppModel _model = AppModel.Shared;
    private IPage? _page;
    private string _target = "dashboard";
    private readonly Stack<string> _back = new();
    private bool _building;

    public MainWindow()
    {
        InitializeComponent();
        Width = Math.Max(MinWidth, _model.Settings.WindowWidth);
        Height = Math.Max(MinHeight, _model.Settings.WindowHeight);
        SettingsButton.ToolTip = Loc.L("Settings", "Einstellungen");
        _model.ServersChanged += OnServersChanged;
        _model.PropertyChanged += OnModelChanged;
        AppUpdate.Changed += OnAppUpdate;
        Closing += OnClosing;
        Closed += (_, _) => { AppUpdate.Changed -= OnAppUpdate; _model.ServersChanged -= OnServersChanged; _model.PropertyChanged -= OnModelChanged; _page?.Leave(); };
        PreviewKeyDown += OnKey;
        MouseUp += (_, e) => { if (e.ChangedButton == MouseButton.XButton1) GoBack(); };
        ShowSignedInState();
    }

    public static MainWindow? Current => Application.Current.Windows.OfType<MainWindow>().FirstOrDefault();

    /// <summary>Opens the detail page of a server (also from the notification area and from messages).</summary>
    public static void OpenServer(string id)
    {
        ((App)Application.Current).ShowMain();
        Current?.Navigate("server:" + id);
    }

    public void SelectServerTab(string tab) => (_page as ServerPage)?.SelectTab(tab);

    private void ShowSignedInState()
    {
        if (_model.SignedIn)
        {
            LoginHost.Content = null;
            LoginHost.Visibility = Visibility.Collapsed;
            MainArea.Visibility = Visibility.Visible;
            BuildNav();
            Navigate(_target, remember: false);
        }
        else
        {
            _page?.Leave();
            _page = null;
            PageHost.Content = null;
            MainArea.Visibility = Visibility.Collapsed;
            LoginHost.Content = new LoginPage();
            LoginHost.Visibility = Visibility.Visible;
        }
    }

    private void OnModelChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(AppModel.SignedIn)) ShowSignedInState();
        if (e.PropertyName == nameof(AppModel.LastError)) UpdateStatusLine();
    }

    private void OnServersChanged()
    {
        if (!_model.SignedIn) return;
        BuildNav();
        _page?.ServersChanged();
        UpdateHeader();
        UpdateStatusLine();
    }

    private void OnAppUpdate() => Dispatcher.Invoke(() => { if (_model.SignedIn) BuildNav(); });

    private void UpdateStatusLine()
    {
        ErrorText.Text = _model.LastError ?? "";
        UpdatedText.Text = _model.LastUpdate is DateTime t
            ? (_model.Demo ? Loc.L("Demo data", "Beispieldaten") : Loc.L("Updated ", "Aktualisiert ") + t.ToString("HH:mm:ss"))
            : "";
    }

    // ---------- Sidebar ----------

    private void BuildNav()
    {
        _building = true;
        Nav.Items.Clear();
        var p = _model.Permissions;
        Add("dashboard", "", Loc.L("Dashboard", "Dashboard"));

        if (_model.GamesShown.Contains("ark"))
        {
            Header("ARK: Survival Ascended");
            var ark = _model.Servers.Where(s => s.IsArk).ToList();
            Add("game:ark", "", Loc.L("Overview", "Übersicht"), $"{ark.Count(s => s.Online)}/{ark.Count}");
            Add("ark:history", "", Loc.L("History", "Verlauf"));
            if (p.CanSeePlayers("ark")) Add("ark:players", "", Loc.L("Players", "Spieler"));
            if (p.CanMessage("ark")) Add("ark:message", "", Loc.L("Send message", "Nachricht senden"));
            if (p.CanControl("ark")) Add("ark:all", "", Loc.L("All servers", "Alle Server"));
        }

        var others = _model.GamesShown.Where(g => g != "ark").ToList();
        if (others.Count > 0)
        {
            Header(Loc.L("Games", "Spiele"));
            foreach (var g in others)
            {
                var list = _model.Servers.Where(s => s.Game == g).ToList();
                Add("game:" + g, Games.Glyph(g), Games.Short(g), list.Count > 0 ? $"{list.Count(s => s.Online)}/{list.Count}" : null);
            }
        }

        Header(Loc.L("Servermanager", "Servermanager"));
        Add("activity", "", Loc.L("Activity", "Aktivität"));
        if (p.IsAdmin && _model.Backend.Pro) Add("users", "", Loc.L("Users", "Benutzer"));   // several users are a Pro feature

        if (p.IsAdmin && _model.Backend.Features.Contains("wartung")) Add("maintenance", "", Loc.L("Maintenance & RAM", "Wartung & RAM"));
        if (_model.Backend.Features.Contains("api")) Add("apikeys", "\uE8D7", Loc.L("API keys", "API-Schlüssel"));
        if (p.IsAdmin && _model.Backend.Features.Contains("wochenbericht")) Add("report", "", Loc.L("Weekly report", "Wochenbericht"));
        Add("updates", "", Loc.L("Updates", "Updates"), AppUpdate.Available ? Loc.L("new", "neu") : null);

        AvatarText.Text =_model.Me.Length > 0 ? _model.Me[..1].ToUpperInvariant() : "?";
        AccountName.Text = _model.Me;
        AccountRole.Text = (p.IsAdmin ? Loc.L("Administrator", "Administrator") : Loc.L("User", "Benutzer"))
                           + (_model.Backend.Pro ? " · Pro" : "");
        SelectNav(_target);
        _building = false;
    }

    private void Header(string text)
    {
        Nav.Items.Add(new ListBoxItem
        {
            Content = new TextBlock { Text = text, Style = (Style)FindResource("Caption"), FontWeight = FontWeights.SemiBold, Margin = new Thickness(4, 12, 0, 2) },
            IsEnabled = false,
            Focusable = false,
            IsHitTestVisible = false,
        });
    }

    private void Add(string target, string glyph, string title, string? badge = null)
    {
        var g = new Grid();
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        g.Children.Add(new TextBlock { Text = glyph, Style = (Style)FindResource("Icon"), Margin = new Thickness(0, 0, 12, 0) });
        var t = new TextBlock { Text = title, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };
        Grid.SetColumn(t, 1);
        g.Children.Add(t);
        if (badge is not null)
        {
            var b = new TextBlock { Text = badge, Style = (Style)FindResource("Caption"), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(8, 0, 4, 0) };
            Grid.SetColumn(b, 2);
            g.Children.Add(b);
        }
        Nav.Items.Add(new ListBoxItem { Content = g, Tag = target, Padding = new Thickness(10, 7, 6, 7) });
    }

    private void SelectNav(string target)
    {
        // a server page highlights its game
        var key = target.StartsWith("server:") && _model.Server(target[7..]) is GameServer s ? "game:" + s.Game : target;
        Nav.SelectedItem = Nav.Items.OfType<ListBoxItem>().FirstOrDefault(i => (string?)i.Tag == key);
    }

    private void Nav_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_building || Nav.SelectedItem is not ListBoxItem { Tag: string target }) return;
        if (target == _target) return;
        Navigate(target);
    }

    // ---------- Pages ----------

    public void Navigate(string target, bool remember = true)
    {
        if (target is "ark" or "minecraft" or "palworld" or "valheim" or "7d2d") target = "game:" + target;
        IPage? page = target switch
        {
            "dashboard" => new DashboardPage(),
            "ark:history" => new HistoryPage(),
            "ark:players" => new ArkPlayersPage(),
            "ark:message" => new BroadcastPage(),
            "ark:all" => new ArkAllPage(),
            "activity" => new ActivityPage(),
            "users" => new UsersPage(),
            "maintenance" => new MaintenancePage(),
            "report" => new WeeklyReportPage(),
            "updates" => new UpdatesPage(),
            "apikeys" => new ApiKeysPage(),
            "settings" => new SettingsPage(),
            _ when target.StartsWith("game:") => new ServerListPage(target[5..]),
            _ when target.StartsWith("server:") && _model.Server(target[7..]) is not null => new ServerPage(target[7..]),
            _ => null,
        };
        if (page is null) { if (target != "dashboard") Navigate("dashboard", false); return; }

        if (remember && _target != target) _back.Push(_target);
        _page?.Leave();
        _page = page;
        _target = target;
        PageHost.Content = page;
        UpdateHeader();
        UpdateStatusLine();
        _building = true;
        SelectNav(target);
        _building = false;
        BackButton.Visibility = _back.Count > 0 && (target.StartsWith("server:") || target == "settings") ? Visibility.Visible : Visibility.Collapsed;
    }

    public void UpdateHeader()
    {
        if (_page is null) return;
        PageTitle.Text = _page.Title;
        PageSubtitle.Text = _page.Subtitle;
        PageSubtitle.Visibility = _page.Subtitle.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        if (!ReferenceEquals(ToolbarHost.Content, _page.Toolbar)) ToolbarHost.Content = _page.Toolbar;
        Title = _page.Title + " – Nightwish Servermanager";
    }

    private void GoBack()
    {
        while (_back.Count > 0)
        {
            var t = _back.Pop();
            if (t.StartsWith("server:") && _model.Server(t[7..]) is null) continue;
            Navigate(t, remember: false);
            return;
        }
    }

    private void Back_Click(object sender, RoutedEventArgs e) => GoBack();
    private void Settings_Click(object sender, RoutedEventArgs e) => Navigate("settings");

    private async void OnKey(object sender, KeyEventArgs e)
    {
        if (!_model.SignedIn) return;
        if (e.Key == Key.F5) { e.Handled = true; await _model.Refresh(); }
        else if (e.Key == Key.Left && Keyboard.Modifiers == ModifierKeys.Alt) { e.Handled = true; GoBack(); }
        else if (Keyboard.Modifiers == ModifierKeys.Control && e.Key >= Key.D1 && e.Key <= Key.D9)
        {
            var items = Nav.Items.OfType<ListBoxItem>().Where(i => i.Tag is string t && (t == "dashboard" || t.StartsWith("game:"))).ToList();
            var i = e.Key - Key.D1;
            if (i < items.Count) { e.Handled = true; Navigate((string)items[i].Tag); }
        }
        else if (e.Key == Key.OemComma && Keyboard.Modifiers == ModifierKeys.Control) { e.Handled = true; Navigate("settings"); }
    }

    private void OnClosing(object? sender, CancelEventArgs e)
    {
        if (WindowState == WindowState.Normal)
        {
            _model.Settings.WindowWidth = Width;
            _model.Settings.WindowHeight = Height;
            _model.Settings.Save();
        }
        // closing hides the window; the app keeps watching the servers in the notification area
        if (_model.Settings.CloseToTray && ((App)Application.Current).Tray is not null && _model.SignedIn)
        {
            e.Cancel = true;
            Hide();
            ((App)Application.Current).Tray!.HintOnce();
        }
        else if (((App)Application.Current).Tray is null || !_model.SignedIn || !_model.Settings.CloseToTray)
        {
            if (!_model.Demo) ((App)Application.Current).Quit();
        }
    }

    /// <summary>Small helper for pages: a status dot.</summary>
    public static Brush StatusBrush(string kind) => (Brush)Application.Current.FindResource(kind switch
    {
        "ok" => "StatusOk",
        "busy" => "StatusBusy",
        "error" => "StatusError",
        _ => "StatusOff",
    });
}
