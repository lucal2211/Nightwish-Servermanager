import Foundation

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
    let baseURL: URL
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

    // MARK: Loose JSON (lists whose fields differ per game)

    func get(_ path: String) async throws -> Any {
        try Self.json(try await getData(path))
    }

    func post(_ path: String, _ body: [String: Any]) async throws -> Any {
        var req = URLRequest(url: try url(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-ARK-Monitor")   // required by the server for every POST (CSRF protection)
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try Self.json(try await send(req))
    }

    // MARK: Typed JSON

    func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await getData(path))
    }

    // MARK: Transport

    private func getData(_ path: String) async throws -> Data {
        var req = URLRequest(url: try url(path))
        req.cachePolicy = .reloadIgnoringLocalCacheData
        return try await send(req)
    }

    /// `signingIn`: a 401 from api/login means wrong password or code; keep the server's text instead of "not signed in".
    private func send(_ req: URLRequest, signingIn: Bool = false) async throws -> Data {
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && !signingIn { throw ApiError.notLoggedIn }
        guard (200..<300).contains(code) else { throw ApiError.http(code, String(data: data, encoding: .utf8) ?? "") }
        return data
    }

    private static func json(_ data: Data) throws -> Any {
        if data.isEmpty { return [String: Any]() }
        return (try? JSONSerialization.jsonObject(with: data)) ?? [String: Any]()
    }

    // MARK: Session

    /// Returns true when two-factor sign-in is on and the 6-digit code is still needed (no session yet).
    func login(user: String, password: String, code: String? = nil) async throws -> Bool {
        var body: [String: Any] = ["name": user, "passwort": password]
        if let c = code?.trimmingCharacters(in: .whitespaces), !c.isEmpty { body["code"] = c }
        var req = URLRequest(url: try url("api/login"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-ARK-Monitor")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let answer = try Self.json(try await send(req, signingIn: true)) as? [String: Any]
        return (answer?["zweiFaktor"] as? Bool) == true
    }

    func logout() async { _ = try? await post("api/logout", [:]) }

    var cookies: [HTTPCookie] { HTTPCookieStorage.shared.cookies(for: baseURL) ?? [] }
}
