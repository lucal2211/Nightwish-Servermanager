import Foundation
import Security

enum ApiError: LocalizedError {
    case badURL
    case http(Int, String)
    case notLoggedIn

    var errorDescription: String? {
        switch self {
        case .badURL: return L("Invalid server address", "Ungültige Server-Adresse")
        case .http(let code, let text): return text.isEmpty ? "HTTP \(code)" : text
        case .notLoggedIn: return L("Not signed in", "Nicht angemeldet")
        }
    }
}

/// Talks to the Nightwish Servermanager web API. The session cookie ("arkmon") lives in HTTPCookieStorage.shared.
final class Api {
    var baseURL: URL
    private let session: URLSession

    init(baseURL: URL) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 20
        session = URLSession(configuration: config)
    }

    private func url(_ path: String) throws -> URL {
        guard let u = URL(string: path, relativeTo: baseURL) else { throw ApiError.badURL }
        return u
    }

    func get(_ path: String) async throws -> Any {
        var req = URLRequest(url: try url(path))
        req.cachePolicy = .reloadIgnoringLocalCacheData
        return try await send(req)
    }

    func post(_ path: String, _ body: [String: Any]) async throws -> Any {
        var req = URLRequest(url: try url(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-ARK-Monitor")   // required by the server for every POST (CSRF protection)
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(req)
    }

    private func send(_ req: URLRequest) async throws -> Any {
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw ApiError.notLoggedIn }
        guard (200..<300).contains(code) else { throw ApiError.http(code, String(data: data, encoding: .utf8) ?? "") }
        if data.isEmpty { return [String: Any]() }
        return (try? JSONSerialization.jsonObject(with: data)) ?? [String: Any]()
    }

    func login(user: String, password: String) async throws {
        _ = try await post("api/login", ["name": user, "passwort": password])
    }

    func logout() async { _ = try? await post("api/logout", [:]) }

    var cookies: [HTTPCookie] { HTTPCookieStorage.shared.cookies(for: baseURL) ?? [] }
}

/// Minimal keychain wrapper for the password (never stored in UserDefaults).
enum Keychain {
    private static let service = "NightwishServermanager"

    static func save(_ value: String, account: String) {
        delete(account: account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(value.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func delete(account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: - Models (parsed loosely, so new fields on the server never break the app)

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
}

enum Games {
    static let order = ["ark", "minecraft", "palworld", "fs25", "7d2d", "subnautica"]
    static func title(_ id: String) -> String {
        switch id {
        case "ark": return "ARK: Survival Ascended"
        case "minecraft": return "Minecraft"
        case "palworld": return "Palworld"
        case "fs25": return "Farming Simulator 25"
        case "7d2d": return "7 Days to Die"
        case "subnautica": return "Subnautica (Nitrox)"
        default: return id
        }
    }
}

private let isoFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return f
}()

func parseDate(_ v: Any?) -> Date? {
    guard let s = v as? String, !s.isEmpty else { return nil }
    return isoFormatter.date(from: String(s.prefix(19)))
}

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
                          uptimeSince: online ? parseDate(d["seit"]) : nil, version: str(d["version"]), updateStatus: str(d["updateStatus"]))
    }

    static func fromGame(_ d: [String: Any], game: String) -> GameServer {
        let id = str(d["id"])
        let online = (d["online"] as? Bool) ?? false
        let players = (d["spieler"] as? [Any])?.count ?? 0
        return GameServer(id: id, game: game, key: id, name: str(d["name"]), online: online, responding: (d["rcon"] as? Bool) ?? false,
                          phase: str(d["phase"]), players: online ? players : 0, maxPlayers: int(d["max"]),
                          detail: [str(d["karte"]), str(d["port"]).isEmpty ? "" : "Port \(str(d["port"]))"].filter { !$0.isEmpty }.joined(separator: " · "),
                          uptimeSince: online ? parseDate(d["seit"]) : nil, version: str(d["version"]), updateStatus: "")
    }
}

func uptimeText(_ since: Date?) -> String {
    guard let s = since else { return "" }
    let m = Int(Date().timeIntervalSince(s) / 60)
    if m < 60 { return "\(m) min" }
    if m < 1440 { return "\(m / 60) h \(m % 60) min" }
    return "\(m / 1440) d \((m % 1440) / 60) h"
}
