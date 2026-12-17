using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;

namespace NightwishWin.Core;

/// <summary>Rights of the signed-in user, as the server reports them in api/ich.</summary>
public sealed class Permissions
{
    public HashSet<string> Rights { get; init; } = [];
    /// <summary>Level per game (Servermanager 1.7+): 0 none, 1 view, 2 control, 3 manage. Empty on older backends.</summary>
    public Dictionary<string, int> Levels { get; init; } = [];

    public bool IsAdmin => Rights.Contains("admin");
    public bool Has(string right) => IsAdmin || Rights.Contains(right);

    public int Level(string game)
    {
        if (IsAdmin) return 3;
        if (Levels.TryGetValue(game, out var l)) return l;
        if (!Has(game)) return 0;
        return Has("servermanager") ? 3 : Has("steuern") ? 2 : 1;
    }

    public bool CanControl(string game) => Level(game) >= 2;
    public bool CanManage(string game) => Level(game) >= 3;
    public bool CanMessage(string game) => Level(game) >= 2;
    public bool CanSeePlayers(string game) => Levels.Count == 0 ? Has(game) && Has("spieler") : Level(game) >= 1;
}

/// <summary>Answer of the public api/info.</summary>
public sealed class BackendInfo
{
    public int ApiVersion { get; init; }
    public List<string> Features { get; init; } = [];
    public bool Pro { get; init; }
    public string Edition { get; init; } = "free";
    public string Version { get; init; } = "";

    public static BackendInfo From(JsonNode n) => new()
    {
        ApiVersion = J.Int(n["api"]) ?? 0,
        Features = J.Strings(n["funktionen"]),
        Pro = J.Bool(n["pro"]),
        Edition = J.Str(n["edition"]) is { Length: > 0 } e ? e : (J.Bool(n["pro"]) ? "pro" : "free"),
        Version = J.Str(n["version"]),
    };
}

/// <summary>One game server (ARK or any other game). Parsed loosely so new server fields never break the app.</summary>
public sealed record GameServer
{
    public required string Id { get; init; }        // "ark:<name>" or the game server id
    public required string Game { get; init; }
    public required string Key { get; init; }       // name (ARK) or id (other games) for control calls
    public required string Name { get; init; }
    public bool Online { get; init; }
    public bool Responding { get; init; }
    public string Phase { get; init; } = "";
    public int Players { get; init; }
    public int? MaxPlayers { get; init; }
    public string Map { get; init; } = "";
    public string Port { get; init; } = "";
    public DateTime? Since { get; init; }
    public string Version { get; init; } = "";
    public string UpdateStatus { get; init; } = "";
    /// <summary>"an" / "aus" when the Servermanager keeps the server running or off; empty when it does not manage it.</summary>
    public string Wanted { get; init; } = "";
    public double? Cpu { get; init; }
    public double? RamGB { get; init; }
    /// <summary>Maintenance mode: crash restarts, hang detection and RAM restarts are paused on the server.</summary>
    public bool Maintenance { get; init; }

    public bool IsArk => Game == "ark";

    public string Detail => string.Join(" · ", new[] { Map, Port.Length > 0 ? "Port " + Port : "" }.Where(s => s.Length > 0));

    public string StatusText
    {
        get
        {
            if (Phase is "startet" or "stoppt" or "update") return PhaseText(Phase);
            if (Maintenance) return Loc.L("Maintenance", "Wartung");
            return Online ? Loc.L("Online", "Online") : Loc.L("Off", "Aus");
        }
    }

    /// <summary>"ok", "busy", "off" — for the status dot.</summary>
    public string StatusKind => Maintenance ? "busy" : !Online ? (Phase is "startet" or "stoppt" or "update" ? "busy" : "off") : (Phase is "startet" or "stoppt" or "update" ? "busy" : "ok");

    public string PlayersText => Online ? (MaxPlayers is int m ? $"{Players} / {m}" : Players.ToString()) : "–";

    public string UptimeText => Online ? Format.Uptime(Since) : "";

    public bool UpdateAvailable => UpdateStatus is "update" or "neustart";

    private static string PhaseText(string p) => p switch
    {
        "startet" or "start" => Loc.L("Starting", "Startet"),
        "stoppt" or "stopp" => Loc.L("Stopping", "Stoppt"),
        "update" or "aktualisiert" => Loc.L("Updating", "Update läuft"),
        "installiert" or "installieren" => Loc.L("Installing", "Installiert"),
        "neustart" => Loc.L("Restarting", "Neustart"),
        "aus" => Loc.L("Off", "Aus"),
        _ => char.ToUpper(p[0]) + p[1..],
    };

    public static GameServer FromArk(JsonObject d)
    {
        var name = J.Str(d["name"]);
        var online = J.Bool(d["online"]);
        return new GameServer
        {
            Id = "ark:" + name, Game = "ark", Key = name, Name = name, Online = online, Responding = J.Bool(d["rcon"]),
            Players = J.Int(d["anzahl"]) ?? 0, MaxPlayers = J.Int(d["max"]), Map = J.Str(d["map"]), Port = J.Str(d["port"]),
            Since = online ? J.Date(d["seit"]) : null, Version = J.Str(d["version"]), UpdateStatus = J.Str(d["updateStatus"]),
            Wanted = J.Str(d["soll"]), Cpu = J.Dbl(d["cpu"]), RamGB = J.Dbl(d["ramGB"]), Maintenance = J.Bool(d["wartung"]),
        };
    }

    public static GameServer FromGame(JsonObject d, string game)
    {
        var id = J.Str(d["id"]);
        var online = J.Bool(d["online"]);
        var players = d["spieler"] is JsonArray a ? a.Count : 0;
        return new GameServer
        {
            Id = id, Game = game, Key = id, Name = J.Str(d["name"]), Online = online, Responding = J.Bool(d["rcon"]),
            Phase = J.Str(d["phase"]), Players = online ? players : 0, MaxPlayers = J.Int(d["max"]), Map = J.Str(d["karte"]),
            Port = J.Str(d["port"]), Since = online ? J.Date(d["seit"]) : null, Version = J.Str(d["version"]), Wanted = J.Str(d["soll"]),
            Cpu = J.Dbl(d["cpu"]), RamGB = J.Dbl(d["ramGB"]), Maintenance = J.Bool(d["wartung"]),
        };
    }
}

public static class Games
{
    public static readonly string[] Order = ["ark", "minecraft", "palworld", "fs25", "7d2d", "subnautica", "valheim", "enshrouded", "satisfactory", "pz", "vrising", "conan", "rust"];

    public static string Title(string id) => id switch
    {
        "ark" => "ARK: Survival Ascended",
        "minecraft" => "Minecraft",
        "palworld" => "Palworld",
        "fs25" => "Farming Simulator 25",
        "7d2d" => "7 Days to Die",
        "subnautica" => "Subnautica (Nitrox)",
        "valheim" => "Valheim",
        "enshrouded" => "Enshrouded",
        "satisfactory" => "Satisfactory",
        "pz" => "Project Zomboid",
        "vrising" => "V Rising",
        "conan" => "Conan Exiles",
        "rust" => "Rust",
        _ => id,
    };

    public static string Short(string id) => id switch
    {
        "ark" => "ARK",
        "fs25" => "FS25",
        "subnautica" => "Subnautica",
        _ => Title(id),
    };

    /// <summary>Segoe Fluent Icons glyph per game.</summary>
    public static string Glyph(string id) => id switch
    {
        "ark" => "",          // game
        "minecraft" => "",
        "palworld" => "",
        "fs25" => "",
        "7d2d" => "",
        "subnautica" => "",
        "valheim" => "",
        "rust" => "",
        _ => "",
    };
}

/// <summary>Which detail pages exist for a game (same table as the iPhone and Mac apps).</summary>
public sealed record GameCapabilities(bool Players = true, bool Console = true, bool Backups = true, bool Command = true, bool Message = true, bool Kick = true, bool Ban = true)
{
    public static GameCapabilities Of(string game) => game switch
    {
        "ark" or "minecraft" or "palworld" or "7d2d" or "rust" or "pz" or "conan" => new(),
        "subnautica" => new(Players: false),
        "fs25" => new(Players: false, Command: false, Message: false),
        "valheim" => new(Command: false, Message: false, Kick: false),
        "enshrouded" => new(Command: false, Message: false, Kick: false, Ban: false),
        "vrising" or "satisfactory" => new(Kick: false, Ban: false),
        _ => new(Command: false, Kick: false, Ban: false),
    };
}

public static class Format
{
    public static string Uptime(DateTime? since)
    {
        if (since is not DateTime s) return "";
        var m = (int)Math.Max(0, (DateTime.Now - s).TotalMinutes);
        if (m < 60) return $"{m} min";
        if (m < 1440) return $"{m / 60} h {m % 60} min";
        return $"{m / 1440} d {m % 1440 / 60} h";
    }

    public static string Ago(DateTime? t)
    {
        if (t is not DateTime d) return "";
        var s = (DateTime.Now - d).TotalSeconds;
        if (s < 60) return Loc.L("just now", "gerade eben");
        if (s < 3600) return Loc.L($"{(int)(s / 60)} min ago", $"vor {(int)(s / 60)} min");
        return d.ToString(Loc.German ? "dd.MM. HH:mm" : "MMM d, HH:mm");
    }
}
