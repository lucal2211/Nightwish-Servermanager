import Foundation
import LocalAuthentication
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    // Persisted settings (password lives in the keychain)
    @AppStorage("serverURL") var serverURL: String = ""
    @AppStorage("userName") var userName: String = ""
    @AppStorage("useFaceID") var useFaceID: Bool = true

    @Published var signedIn = false
    @Published var locked = false
    @Published var servers: [GameServer] = []
    @Published var games: [String] = []
    @Published var permissions: [String] = []
    @Published var lastError: String?
    @Published var loading = false
    @Published var lastUpdate: Date?

    private(set) var api: Api?
    private var refreshTask: Task<Void, Never>?

    init() {
        if let u = URL(string: serverURL), !serverURL.isEmpty, !userName.isEmpty, Keychain.load(account: userName) != nil {
            api = Api(baseURL: u)
            signedIn = true
            locked = useFaceID
        }
    }

    var canControl: Bool { permissions.contains("steuern") || permissions.contains("admin") }

    // MARK: Sign in / out

    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "https://" + s }
        if !s.hasSuffix("/") { s += "/" }
        return URL(string: s)
    }

    func signIn(url raw: String, user: String, password: String) async {
        lastError = nil
        guard let u = AppModel.normalize(raw) else { lastError = ApiError.badURL.localizedDescription; return }
        let a = Api(baseURL: u)
        loading = true
        defer { loading = false }
        do {
            try await a.login(user: user, password: password)
            serverURL = u.absoluteString
            userName = user
            Keychain.save(password, account: user)
            api = a
            signedIn = true
            locked = false
            await refresh()
            startAutoRefresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func signOut() async {
        await api?.logout()
        Keychain.delete(account: userName)
        HTTPCookieStorage.shared.cookies?.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
        refreshTask?.cancel()
        servers = []
        signedIn = false
        api = nil
    }

    /// Re-login silently with the stored password (session cookie expired or server restarted).
    private func relogin() async -> Bool {
        guard let a = api, let pw = Keychain.load(account: userName) else { return false }
        do { try await a.login(user: userName, password: pw); return true } catch { lastError = error.localizedDescription; return false }
    }

    private func call<T>(_ op: (Api) async throws -> T) async throws -> T {
        guard let a = api else { throw ApiError.notLoggedIn }
        do { return try await op(a) } catch ApiError.notLoggedIn {
            if await relogin() { return try await op(a) }
            throw ApiError.notLoggedIn
        }
    }

    // MARK: Face ID

    func lockIfNeeded() { if signedIn && useFaceID { locked = true } }
    func unlockIfNeeded() { if locked { Task { await unlock() } } else if signedIn { Task { await refresh() } } }

    func unlock() async {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { locked = false; return }
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: L("Unlock Nightwish Servermanager", "Nightwish Servermanager entsperren"))
            if ok { locked = false; await refresh(); startAutoRefresh() }
        } catch {
            // stays locked; user can retry
        }
    }

    // MARK: Data

    func startAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, self.signedIn, !self.locked else { continue }
                await self.refresh()
            }
        }
    }

    func refresh() async {
        guard signedIn, !locked else { return }
        do {
            let me = try await call { try await $0.get("api/ich") } as? [String: Any] ?? [:]
            permissions = (me["rechte"] as? [String]) ?? []
            let off = (me["aus"] as? [String]) ?? []
            let admin = permissions.contains("admin")
            games = Games.order.filter { !off.contains($0) && (admin || permissions.contains($0)) }

            var list: [GameServer] = []
            for g in games {
                if g == "ark" {
                    let st = try await call { try await $0.get("api/status") } as? [String: Any] ?? [:]
                    list += ((st["server"] as? [[String: Any]]) ?? []).map(GameServer.fromArk)
                } else {
                    let arr = try await call { try await $0.get("api/spiel/liste?spiel=\(g)") } as? [[String: Any]] ?? []
                    list += arr.map { GameServer.fromGame($0, game: g) }
                }
            }
            servers = list
            lastUpdate = Date()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// action: start | stop | restart. warnMinutes only for stop/restart.
    func control(_ s: GameServer, action: String, warnMinutes: Int = 0) async -> String {
        do {
            let r: Any
            if s.game == "ark" {
                r = try await call { try await $0.post("api/steuerung", ["server": s.key, "aktion": action, "minuten": warnMinutes]) }
            } else {
                r = try await call { try await $0.post("api/spiel/steuerung", ["id": s.key, "aktion": action, "minuten": warnMinutes]) }
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await refresh()
            return str((r as? [String: Any])?["meldung"]).isEmpty ? L("Done", "Erledigt") : str((r as? [String: Any])?["meldung"])
        } catch {
            return error.localizedDescription
        }
    }
}
