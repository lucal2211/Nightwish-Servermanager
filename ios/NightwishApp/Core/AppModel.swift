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
    @Published var permissions = Permissions()
    @Published var backend = BackendInfo.legacy
    @Published var lastError: String?
    @Published var loading = false
    @Published var lastUpdate: Date?
    /// Two-factor sign-in is on for this account: the login screen asks for the 6-digit code.
    @Published var needsCode = false

    private(set) var api: Api?
    /// Sample data without a server (screenshots of the Mac app on GitHub). Never set in normal use.
    var demo = false
    private var refreshTask: Task<Void, Never>?

    init() {
        if let u = URL(string: serverURL), !serverURL.isEmpty, !userName.isEmpty, Keychain.load(account: userName) != nil {
            api = Api(baseURL: u)
            signedIn = true
            locked = useFaceID
        }
    }

    var canControl: Bool { permissions.canControl }

    func server(_ id: String) -> GameServer? { servers.first { $0.id == id } }

    // MARK: Sign in / out

    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "https://" + s }
        if !s.hasSuffix("/") { s += "/" }
        return URL(string: s)
    }

    func signIn(url raw: String, user: String, password: String, code: String = "") async {
        lastError = nil
        guard let u = AppModel.normalize(raw) else { lastError = ApiError.badURL.localizedDescription; return }
        let a = Api(baseURL: u)
        loading = true
        defer { loading = false }
        do {
            if try await a.login(user: user, password: password, code: needsCode ? code : nil) {
                needsCode = true
                return
            }
            needsCode = false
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
        permissions = Permissions()
        backend = .legacy
        needsCode = false
        signedIn = false
        api = nil
    }

    /// Re-login silently with the stored password (session cookie expired or server restarted).
    /// With two-factor sign-in that is not possible: back to the login screen, which asks for the code.
    private func relogin() async -> Bool {
        guard let a = api, let pw = Keychain.load(account: userName) else { return false }
        do {
            if try await a.login(user: userName, password: pw) {
                refreshTask?.cancel()
                needsCode = true
                signedIn = false
                lastError = L("Your session has expired. Please enter the code from your authenticator app.",
                              "Deine Sitzung ist abgelaufen. Bitte gib den Code aus deiner Authenticator-App ein.")
                return false
            }
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Password stored for the current user, to fill the login screen after the session expired.
    var storedPassword: String { Keychain.load(account: userName) ?? "" }

    /// Runs an API call and signs in again once if the session has expired.
    func call<T>(_ op: (Api) async throws -> T) async throws -> T {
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
                try? await Task.sleep(for: .seconds(15))
                guard let self, self.signedIn, !self.locked else { continue }
                await self.refresh()
            }
        }
    }

    func refresh() async {
        guard signedIn, !locked, !demo else { return }
        do {
            // api/info is public and new; older backends answer 404 -> keep the legacy feature set
            if let info = try? await call({ try await $0.get("api/info", as: BackendInfo.self) }) { backend = info }

            let me = try await call { try await $0.get("api/ich", as: Me.self) }
            permissions = Permissions(rights: Set(me.rechte), levels: me.stufen)
            let off = me.aus
            games = Games.order.filter { !off.contains($0) && permissions.has($0) }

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

    /// action: start | stop | restart. warnMinutes only for stop/restart. Free for everyone with the "steuern" right.
    func control(_ s: GameServer, action: String, warnMinutes: Int = 0) async -> String {
        do {
            let r: Any
            if s.game == "ark" {
                r = try await call { try await $0.post("api/steuerung", ["server": s.key, "aktion": action, "minuten": warnMinutes]) }
            } else {
                r = try await call { try await $0.post("api/spiel/steuerung", ["id": s.key, "aktion": action, "minuten": warnMinutes]) }
            }
            try? await Task.sleep(for: .milliseconds(1500))
            await refresh()
            let text = str((r as? [String: Any])?["meldung"])
            return text.isEmpty ? L("Done", "Erledigt") : text
        } catch {
            return error.localizedDescription
        }
    }
}
