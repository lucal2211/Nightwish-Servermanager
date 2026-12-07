import Foundation

typealias JSON = [String: Any]

// MARK: - Loose JSON helpers

func bool(_ v: Any?) -> Bool {
    if let b = v as? Bool { return b }
    if let n = v as? NSNumber { return n.boolValue }
    if let s = v as? String { return s == "true" || s == "1" }
    return false
}

func dbl(_ v: Any?) -> Double? {
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}

func strings(_ v: Any?) -> [String] {
    if let a = v as? [Any] { return a.map { str($0) }.filter { !$0.isEmpty } }
    if let s = v as? String, !s.isEmpty { return [s] }
    return []
}

func objects(_ v: Any?) -> [JSON] {
    if let a = v as? [JSON] { return a }
    if let o = v as? JSON { return [o] }   // PowerShell sends a one-element list as a plain object
    return []
}

/// true for JSON booleans (they arrive as NSNumber, like numbers).
func isJSONBool(_ v: Any?) -> Bool {
    guard let n = v as? NSNumber else { return false }
    return CFGetTypeID(n) == CFBooleanGetTypeID()
}

/// Percent-encodes a value for use in a query string (server names contain spaces).
func q(_ s: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&+=?#")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
}

/// The server's answer text: "meldung", "antwort" or "ergebnis" (list).
func resultText(_ r: Any) -> String {
    let d = r as? JSON ?? [:]
    if let m = d["meldung"] as? String, !m.isEmpty { return m }
    if let a = d["antwort"] as? String, !a.isEmpty { return a }
    let e = strings(d["ergebnis"])
    if !e.isEmpty { return e.joined(separator: "\n") }
    return L("Done", "Erledigt")
}

// MARK: - Calls

extension AppModel {
    func getJSON(_ path: String) async throws -> JSON {
        try await call { try await $0.get(path) } as? JSON ?? [:]
    }

    func getList(_ path: String) async throws -> [JSON] {
        let value: Any = try await call { api in try await api.get(path) }
        return objects(value)
    }

    @discardableResult
    func postJSON(_ path: String, _ body: JSON) async throws -> JSON {
        try await call { try await $0.post(path, body) } as? JSON ?? [:]
    }

    /// POST that never throws: returns the server's message or the error text (for alerts).
    func send(_ path: String, _ body: JSON) async -> String {
        do { return resultText(try await postJSON(path, body)) } catch { return error.localizedDescription }
    }

    /// Server action through the right endpoint (ARK or other games). Refreshes the list afterwards.
    func serverAction(_ s: GameServer, _ action: String, extra: JSON = [:]) async -> String {
        var body = extra
        body["aktion"] = action
        let text: String
        if s.game == "ark" {
            body["server"] = s.key
            text = await send("api/steuerung", body)
        } else {
            body["id"] = s.key
            text = await send("api/spiel/steuerung", body)
        }
        Task { try? await Task.sleep(for: .seconds(1)); await refresh() }
        return text
    }

    /// Path for per-server GET calls: ARK uses ?server=<name>, the other games ?id=<id>.
    func serverQuery(_ s: GameServer) -> String {
        s.game == "ark" ? "server=\(q(s.key))" : "id=\(q(s.key))"
    }

    /// Body key for per-server POST calls.
    func serverBody(_ s: GameServer, _ extra: JSON = [:]) -> JSON {
        var b = extra
        if s.game == "ark" { b["server"] = s.key } else { b["id"] = s.key }
        return b
    }
}
