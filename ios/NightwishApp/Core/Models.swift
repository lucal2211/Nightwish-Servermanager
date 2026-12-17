import Foundation

// MARK: - Account and backend

/// Answer of GET api/ich.
struct Me: Decodable {
    let name: String
    let rechte: [String]
    let aus: [String]
    let sprache: String?
    /// Level per game since Servermanager 1.7: 0 none, 1 view, 2 control, 3 manage. Empty on older versions.
    let stufen: [String: Int]

    private enum CodingKeys: String, CodingKey { case name, rechte, aus, sprache, stufen }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        rechte = Me.list(c, .rechte)
        aus = Me.list(c, .aus)
        sprache = try? c.decode(String.self, forKey: .sprache)
        stufen = ((try? c.decode([String: Int?].self, forKey: .stufen)) ?? [:]).compactMapValues { $0 }
    }

    /// PowerShell sometimes sends a one-element list as a plain string; accept both.
    private static func list(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> [String] {
        if let a = try? c.decode([String].self, forKey: key) { return a }
        if let s = try? c.decode(String.self, forKey: key) { return [s] }
        return []
    }
}

/// Answer of GET api/info (public). Older backends do not have it; then `BackendInfo.legacy` is used.
struct BackendInfo: Decodable {
    let api: Int
    let funktionen: [String]
    /// The connected Servermanager has a Pro license (checked by the backend, sold outside the app).
    var pro: Bool = false
    /// Last license check + 14 days; nil for the owner's release or without a license.
    var proBis: Date? = nil
    var edition: String = "free"

    init(api: Int, funktionen: [String], pro: Bool = false, proBis: Date? = nil, edition: String = "free") {
        self.api = api
        self.funktionen = funktionen
        self.pro = pro
        self.proBis = proBis
        self.edition = edition
    }

    private enum Keys: String, CodingKey { case api, funktionen, pro, proBis, edition }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        api = (try? c.decode(Int.self, forKey: .api)) ?? 0
        funktionen = (try? c.decode([String].self, forKey: .funktionen)) ?? []
        pro = (try? c.decode(Bool.self, forKey: .pro)) ?? false
        proBis = parseDate(try? c.decode(String.self, forKey: .proBis))
        edition = (try? c.decode(String.self, forKey: .edition)) ?? (pro ? "pro" : "free")
    }

    static let legacy = BackendInfo(api: 0, funktionen: ["status", "steuerung", "spiele"])
    func supports(_ feature: String) -> Bool { funktionen.contains(feature) }
}

/// Rights of the signed-in user, as the server reports them (api/ich already expands admin to all rights).
struct Permissions {
    var rights: Set<String> = []
    /// Level per game (Servermanager 1.7+). Empty: older backend, then the global rights apply to every game.
    var levels: [String: Int] = [:]

    func has(_ right: String) -> Bool { rights.contains("admin") || rights.contains(right) }

    /// 0 none, 1 view, 2 control, 3 manage.
    func level(_ game: String) -> Int {
        if isAdmin { return 3 }
        if let l = levels[game] { return l }
        if !has(game) { return 0 }
        return has("servermanager") ? 3 : has("steuern") ? 2 : 1
    }
    /// Start/stop for servers of this game.
    func canControl(_ game: String) -> Bool { level(game) >= 2 }
    /// Console, backups, settings, mods, files, logs for servers of this game.
    func canManage(_ game: String) -> Bool { level(game) >= 3 }
    func canSeePlayers(_ game: String) -> Bool { levels.isEmpty ? (has(game) && canSeePlayers) : level(game) >= 1 }
    func canMessage(_ game: String) -> Bool { level(game) >= 2 }
    var isAdmin: Bool { rights.contains("admin") }
    var canControl: Bool { has("steuern") }
    var canManage: Bool { has("servermanager") }
    var canSeePlayers: Bool { has("spieler") }
    var canMessage: Bool { has("nachricht") }
}

// MARK: - Servers

/// Models are parsed loosely, so new fields on the server never break the app.
struct GameServer: Identifiable, Hashable {
    let id: String          // "ark:<name>" or the game server id
    let game: String        // ark, minecraft, palworld, fs25, 7d2d, subnautica
    let key: String         // name (ARK) or id (other games) used for control calls
    let name: String
    let online: Bool
    let responding: Bool
    let phase: String
    let players: Int
    let maxPlayers: Int?
    let detail: String
    let uptimeSince: Date?
    let version: String
    let updateStatus: String
    /// What the Servermanager keeps the server at: "an", "aus", or empty when it does not manage it (Servermanager 1.8+ for ARK).
    var wanted: String = ""
    /// Maintenance mode (Servermanager 1.10): crash restart, hang detection and RAM restart pause.
    var maintenance: Bool = false
}

/// Navigation target for a server detail page. Only the id, so the page always shows fresh data.
struct ServerRoute: Hashable {
    let id: String
}

enum Games {
    static let order = ["ark", "minecraft", "palworld", "fs25", "7d2d", "subnautica", "valheim", "enshrouded", "satisfactory", "pz", "vrising", "conan", "rust"]

    static func title(_ id: String) -> String {
        switch id {
        case "ark": return "ARK: Survival Ascended"
        case "minecraft": return "Minecraft"
        case "palworld": return "Palworld"
        case "fs25": return "Farming Simulator 25"
        case "7d2d": return "7 Days to Die"
        case "subnautica": return "Subnautica (Nitrox)"
        case "valheim": return "Valheim"
        case "enshrouded": return "Enshrouded"
        case "satisfactory": return "Satisfactory"
        case "pz": return "Project Zomboid"
        case "vrising": return "V Rising"
        case "conan": return "Conan Exiles"
        case "rust": return "Rust"
        default: return id
        }
    }
}

/// Which detail pages and actions exist for a game. Mirrors what the backend offers per game.
struct GameCapabilities {
    var players = false
    var console = false
    var backups = true
    var settings = true
    var mods = false
    var files = false
    /// The console accepts commands (RCON, telnet or server API); otherwise it only shows the output.
    var command = true
    /// "Message to all players" works.
    var message = true
    var kick = true
    var ban = true
    /// Mods are Steam Workshop items (Conan Exiles, Project Zomboid).
    var workshop = false

    static func of(_ game: String) -> GameCapabilities {
        switch game {
        case "ark": return GameCapabilities(players: true, console: true, mods: true)
        case "minecraft": return GameCapabilities(players: true, console: true, mods: true, files: true)
        case "palworld": return GameCapabilities(players: true, console: true, files: true)
        case "7d2d": return GameCapabilities(players: true, console: true, files: true)
        case "subnautica": return GameCapabilities(console: true, files: true)
        case "fs25": return GameCapabilities(console: true, files: true, command: false, message: false)
        // Steam games added in Servermanager 1.2
        case "rust": return GameCapabilities(players: true, console: true, files: true)
        case "pz", "conan": return GameCapabilities(players: true, console: true, mods: true, files: true, workshop: true)
        case "valheim": return GameCapabilities(players: true, console: true, files: true, command: false, message: false, kick: false)
        case "enshrouded": return GameCapabilities(players: true, console: true, files: true, command: false, message: false, kick: false, ban: false)
        case "vrising", "satisfactory": return GameCapabilities(players: true, console: true, files: true, kick: false, ban: false)
        default: return GameCapabilities(players: true, console: true, files: true, command: false, kick: false, ban: false)
        }
    }
}

// MARK: - Parsing helpers

private let isoFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return f
}()

func parseDate(_ v: Any?) -> Date? {
    guard let s = v as? String, !s.isEmpty else { return nil }
    if let d = isoFormatter.date(from: String(s.prefix(19))) { return d }
    return dayFormatter.date(from: String(s.prefix(10)))
}

private let dayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f
}()

func str(_ v: Any?) -> String {
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
}

func int(_ v: Any?) -> Int? {
    if let n = v as? NSNumber { return n.intValue }
    if let s = v as? String { return Int(s) }
    return nil
}

extension GameServer {
    static func fromArk(_ d: [String: Any]) -> GameServer {
        let name = str(d["name"])
        let online = (d["online"] as? Bool) ?? false
        let rcon = (d["rcon"] as? Bool) ?? false
        return GameServer(id: "ark:\(name)", game: "ark", key: name, name: name, online: online, responding: rcon, phase: "",
                          players: int(d["anzahl"]) ?? 0, maxPlayers: int(d["max"]),
                          detail: [str(d["map"]), str(d["port"]).isEmpty ? "" : "Port \(str(d["port"]))"].filter { !$0.isEmpty }.joined(separator: " · "),
                          uptimeSince: online ? parseDate(d["seit"]) : nil, version: str(d["version"]), updateStatus: str(d["updateStatus"]), wanted: str(d["soll"]), maintenance: bool(d["wartung"]))
    }

    static func fromGame(_ d: [String: Any], game: String) -> GameServer {
        let id = str(d["id"])
        let online = (d["online"] as? Bool) ?? false
        let players = (d["spieler"] as? [Any])?.count ?? 0
        return GameServer(id: id, game: game, key: id, name: str(d["name"]), online: online, responding: (d["rcon"] as? Bool) ?? false,
                          phase: str(d["phase"]), players: online ? players : 0, maxPlayers: int(d["max"]),
                          detail: [str(d["karte"]), str(d["port"]).isEmpty ? "" : "Port \(str(d["port"]))"].filter { !$0.isEmpty }.joined(separator: " · "),
                          uptimeSince: online ? parseDate(d["seit"]) : nil, version: str(d["version"]), updateStatus: "", wanted: str(d["soll"]), maintenance: bool(d["wartung"]))
    }
}

func uptimeText(_ since: Date?) -> String {
    guard let s = since else { return "" }
    let m = Int(Date().timeIntervalSince(s) / 60)
    if m < 60 { return "\(m) min" }
    if m < 1440 { return "\(m / 60) h \(m % 60) min" }
    return "\(m / 1440) d \((m % 1440) / 60) h"
}
