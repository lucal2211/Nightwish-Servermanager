using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using System.Windows.Threading;

namespace NightwishWin.Core;

/// <summary>Signed-in state, server list and all calls to the Servermanager. Lives on the UI thread.</summary>
public sealed class AppModel : INotifyPropertyChanged
{
    public static AppModel Shared { get; } = new();

    public Settings Settings { get; } = Settings.Load();
    public Api? Api { get; private set; }

    private bool _signedIn;
    public bool SignedIn { get => _signedIn; private set => Set(ref _signedIn, value); }

    private bool _needsCode;
    public bool NeedsCode { get => _needsCode; private set => Set(ref _needsCode, value); }

    private string? _lastError;
    public string? LastError { get => _lastError; set => Set(ref _lastError, value); }

    private DateTime? _lastUpdate;
    public DateTime? LastUpdate { get => _lastUpdate; private set => Set(ref _lastUpdate, value); }

    public IReadOnlyList<GameServer> Servers { get; private set; } = [];
    public IReadOnlyList<string> GamesShown { get; private set; } = [];
    public Permissions Permissions { get; private set; } = new();
    public BackendInfo Backend { get; private set; } = new();
    public string Me { get; private set; } = "";

    /// <summary>Sample data without a server (screenshots for the README). Never set in normal use.</summary>
    public bool Demo { get; private set; }

    /// <summary>Fired after every refresh of the server list (UI thread).</summary>
    public event Action? ServersChanged;
    public event PropertyChangedEventHandler? PropertyChanged;

    private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromSeconds(15) };
    private bool _refreshing;

    private AppModel()
    {
        _timer.Tick += async (_, _) => await Refresh();
    }

    public GameServer? Server(string id) => Servers.FirstOrDefault(s => s.Id == id);

    public static Uri? Normalize(string raw)
    {
        var s = raw.Trim();
        if (s.Length == 0) return null;
        if (!s.StartsWith("http://", StringComparison.OrdinalIgnoreCase) && !s.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            s = (s.StartsWith("localhost") || s.StartsWith("127.") || s.StartsWith("192.168.") ? "http://" : "https://") + s;
        if (!s.EndsWith('/')) s += "/";
        return Uri.TryCreate(s, UriKind.Absolute, out var u) ? u : null;
    }

    /// <summary>Signs in silently with the stored password at app start. False: show the login page.</summary>
    public async Task<bool> TryResume()
    {
        if (Settings.ServerUrl.Length == 0 || Settings.UserName.Length == 0) return false;
        var pw = Credentials.Load(Settings.ServerUrl, Settings.UserName);
        var u = Normalize(Settings.ServerUrl);
        if (pw is null || u is null) return false;
        Api = new Api(u);
        try
        {
            if (await Api.Login(Settings.UserName, pw)) { NeedsCode = true; return false; }
        }
        catch (Exception e)
        {
            LastError = Message(e);
            // offline at start: still show the main window with the error, it retries every 15 s
            if (e is ApiException { Code: 401 or 403 or 429 }) return false;
        }
        SignedIn = true;
        await Refresh();
        _timer.Start();
        return true;
    }

    public async Task SignIn(string address, string user, string password, string code)
    {
        LastError = null;
        var u = Normalize(address);
        if (u is null) { LastError = Loc.L("Invalid server address", "Ungültige Server-Adresse"); return; }
        var api = new Api(u);
        try
        {
            if (await api.Login(user, password, NeedsCode ? code : null)) { NeedsCode = true; return; }
            NeedsCode = false;
            Settings.ServerUrl = u.ToString();
            Settings.UserName = user;
            Settings.Save();
            Credentials.Save(Settings.ServerUrl, user, password);
            Api = api;
            SignedIn = true;
            await Refresh();
            _timer.Start();
        }
        catch (Exception e)
        {
            LastError = Message(e);
        }
    }

    public async Task SignOut()
    {
        _timer.Stop();
        if (Api is not null) await Api.Logout();
        Credentials.Delete(Settings.ServerUrl, Settings.UserName);
        Api = null;
        Servers = [];
        GamesShown = [];
        Permissions = new();
        NeedsCode = false;
        SignedIn = false;
        ServersChanged?.Invoke();
    }

    /// <summary>Runs an API call and signs in again once if the session has expired.</summary>
    public async Task<T> Call<T>(Func<Api, Task<T>> op)
    {
        var a = Api ?? throw new NotLoggedInException();
        try { return await op(a); }
        catch (NotLoggedInException)
        {
            var pw = Credentials.Load(Settings.ServerUrl, Settings.UserName);
            if (pw is null) throw;
            if (await a.Login(Settings.UserName, pw))
            {
                NeedsCode = true;
                _timer.Stop();
                SignedIn = false;
                LastError = Loc.L("Your session has expired. Please enter the code from your authenticator app.",
                                  "Deine Sitzung ist abgelaufen. Bitte gib den Code aus deiner Authenticator-App ein.");
                throw;
            }
            return await op(a);
        }
    }

    public Task<JsonNode> Get(string path) => Call(a => a.Get(path));
    public Task<JsonNode> Post(string path, Dictionary<string, object?> body) => Call(a => a.Post(path, body));

    /// <summary>POST that never throws: the server's message or the error text.</summary>
    public async Task<string> Send(string path, Dictionary<string, object?> body)
    {
        try { return J.ResultText(await Post(path, body)); }
        catch (Exception e) { return Message(e); }
    }

    public static string Message(Exception e) => e switch
    {
        System.Net.Http.HttpRequestException => Loc.L("The Servermanager cannot be reached. Check the address and your connection.",
                                                      "Der Servermanager ist nicht erreichbar. Prüfe die Adresse und deine Verbindung."),
        TaskCanceledException => Loc.L("The Servermanager did not answer in time.", "Der Servermanager hat nicht rechtzeitig geantwortet."),
        _ => e.Message,
    };

    public async Task Refresh()
    {
        if (!SignedIn || Demo || _refreshing) return;
        _refreshing = true;
        try
        {
            try { Backend = BackendInfo.From(await Get("api/info")); } catch { /* older backends: keep the defaults */ }

            var me = await Get("api/ich");
            Me = J.Str(me["name"]);
            var levels = new Dictionary<string, int>();
            if (me["stufen"] is JsonObject st)
                foreach (var (k, v) in st) if (J.Int(v) is int l) levels[k] = l;
            Permissions = new Permissions { Rights = J.Strings(me["rechte"]).ToHashSet(), Levels = levels };
            var off = J.Strings(me["aus"]);
            if (Settings.Language == "auto" && J.Str(me["sprache"]) is { Length: > 0 } lang) Loc.German = lang == "de";
            GamesShown = Games.Order.Where(g => !off.Contains(g) && Permissions.Level(g) >= 1).ToList();

            var list = new List<GameServer>();
            foreach (var g in GamesShown)
            {
                if (g == "ark")
                {
                    var st2 = await Get("api/status");
                    list.AddRange(J.Objects(st2["server"]).Select(GameServer.FromArk));
                }
                else
                {
                    var arr = await Get("api/spiel/liste?spiel=" + g);
                    list.AddRange(J.Objects(arr).Select(o => GameServer.FromGame(o, g)));
                }
            }
            Servers = list;
            LastUpdate = DateTime.Now;
            LastError = null;
        }
        catch (Exception e)
        {
            LastError = Message(e);
        }
        finally
        {
            _refreshing = false;
        }
        ServersChanged?.Invoke();
    }

    /// <summary>action: start | stop | restart (and the extra ARK actions). warnMinutes only for stop/restart.</summary>
    public async Task<string> Control(GameServer s, string action, int warnMinutes = 0, Dictionary<string, object?>? extra = null)
    {
        if (Demo) return Loc.L("Demo mode: nothing was sent.", "Demo-Modus: es wurde nichts gesendet.");
        var body = extra ?? [];
        body["aktion"] = action;
        body["minuten"] = warnMinutes;
        if (s.IsArk) body["server"] = s.Key; else body["id"] = s.Key;
        var text = await Send(s.IsArk ? "api/steuerung" : "api/spiel/steuerung", body);
        await Task.Delay(1500);
        await Refresh();
        return text;
    }

    public string ServerQuery(GameServer s) => s.IsArk ? "server=" + J.Q(s.Key) : "id=" + J.Q(s.Key);

    public Dictionary<string, object?> ServerBody(GameServer s, Dictionary<string, object?>? extra = null)
    {
        var b = extra ?? [];
        if (s.IsArk) b["server"] = s.Key; else b["id"] = s.Key;
        return b;
    }

    public void LoadDemo()
    {
        Demo = true;
        SignedIn = true;
        Me = "Luca";
        Permissions = new Permissions { Rights = ["admin"] };
        Backend = new BackendInfo { Pro = true, Edition = "pro", Version = "1.9.0", ApiVersion = 1 };
        GamesShown = ["ark", "minecraft", "palworld", "7d2d", "valheim"];
        var now = DateTime.Now;
        GameServer Ark(string n, string map, int port, bool on, int pl, double h, string upd = "") => new()
        {
            Id = "ark:" + n, Game = "ark", Key = n, Name = n, Online = on, Responding = on, Players = on ? pl : 0, MaxPlayers = 70,
            Map = map + "_WP", Port = port.ToString(), Since = on ? now.AddHours(-h) : null, Version = "83.21", UpdateStatus = upd, Wanted = on ? "an" : "aus",
            Cpu = on ? 4 + pl * 0.7 : null, RamGB = on ? 11.5 + pl * 0.2 : null,
        };
        Servers =
        [
            Ark("Aberration", "Aberration", 7781, false, 0, 0),
            Ark("Dragontopia", "Dragontopia", 7830, true, 3, 7),
            Ark("Extinction", "Extinction", 7783, true, 0, 50, "update"),
            Ark("Ragnarok", "Ragnarok", 7785, true, 7, 12),
            Ark("ScorchedEarth", "ScorchedEarth", 7779, true, 4, 3.5),
            Ark("TheIsland", "TheIsland", 7777, true, 12, 26),
            Ark("Valguero", "Valguero", 7787, false, 0, 0),
            new() { Id = "mc1", Game = "minecraft", Key = "mc1", Name = "Book of Dragons", Online = true, Players = 5, MaxPlayers = 20, Map = "NeoForge 1.21.1", Port = "25565", Since = now.AddHours(-30), Wanted = "an" },
            new() { Id = "mc2", Game = "minecraft", Key = "mc2", Name = "Creative", Online = false, MaxPlayers = 10, Map = "Paper 1.21.4", Port = "25566", Wanted = "aus" },
            new() { Id = "pal1", Game = "palworld", Key = "pal1", Name = "Nightwish Palworld", Online = true, Players = 2, MaxPlayers = 32, Port = "8211", Since = now.AddHours(-5), Wanted = "an" },
            new() { Id = "7d1", Game = "7d2d", Key = "7d1", Name = "Horde Night", Online = false, Phase = "startet", MaxPlayers = 8, Port = "26900" },
            new() { Id = "vh1", Game = "valheim", Key = "vh1", Name = "Midgard", Online = true, Players = 1, MaxPlayers = 10, Port = "2456", Since = now.AddMinutes(-95), Wanted = "an" },
        ];
        LastUpdate = now;
        ServersChanged?.Invoke();
    }

    private void Set<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
    }
}
