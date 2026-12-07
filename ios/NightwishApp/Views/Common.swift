import SwiftUI

extension View {
    /// Shows `message` as an alert while it is not nil.
    func messageAlert(_ message: Binding<String?>) -> some View {
        alert(message.wrappedValue ?? "", isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })) {
            Button("OK") {}
        }
    }
}

/// Error banner at the top of a list.
struct ErrorRow: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
    }
}

/// A button that asks before running a dangerous action.
struct ConfirmButton: View {
    let title: String
    let icon: String
    let question: String
    var role: ButtonRole? = .destructive
    let action: () -> Void
    @State private var asking = false

    var body: some View {
        Button(role: role) { asking = true } label: { Label(title, systemImage: icon) }
            .confirmationDialog(question, isPresented: $asking, titleVisibility: .visible) {
                Button(title, role: role) { action() }
            }
    }
}

/// Monospaced, selectable log/console lines, newest at the bottom; scrolls down when new lines arrive.
struct LogLinesView: View {
    let lines: [String]
    var filter: String = ""

    private var shown: [String] {
        filter.isEmpty ? lines : lines.filter { $0.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView([.vertical]) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, line in
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(color(line))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(i)
                    }
                }
                .padding(8)
            }
            .background(Color.black.opacity(0.35))
            .onChange(of: shown.count) { _, n in if n > 0 { proxy.scrollTo(n - 1, anchor: .bottom) } }
            .onAppear { if !shown.isEmpty { proxy.scrollTo(shown.count - 1, anchor: .bottom) } }
        }
    }

    private func color(_ line: String) -> Color {
        let l = line.lowercased()
        if l.contains("error") || l.contains("fehler") || l.contains("exception") { return .red }
        if l.contains("warn") { return .orange }
        return .primary
    }
}

/// Full-screen text editor with save (INI files, config files).
struct TextFileEditor: View {
    let title: String
    let load: () async throws -> (text: String, note: String?)
    let save: (String) async -> String
    var readOnly = false

    @State private var text = ""
    @State private var original = ""
    @State private var note: String?
    @State private var error: String?
    @State private var message: String?
    @State private var loading = true
    @State private var saving = false

    var body: some View {
        VStack(spacing: 0) {
            if let n = note {
                Text(n).font(.caption).foregroundStyle(.secondary).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let e = error { ErrorRow(text: e).padding(8) }
            if loading {
                ProgressView().frame(maxHeight: .infinity)
            } else {
                TextEditor(text: $text)
                    .font(.system(size: 12, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .background(Color.black.opacity(0.35))
                    .disabled(readOnly)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !readOnly {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save", "Speichern")) {
                        saving = true
                        Task { message = await save(text); original = text; saving = false }
                    }
                    .disabled(text == original || saving)
                }
            }
        }
        .task {
            do { let r = try await load(); text = r.text; original = r.text; note = r.note } catch { self.error = error.localizedDescription }
            loading = false
        }
        .messageAlert($message)
    }
}

/// Edits a flat dictionary of settings: booleans as switches, everything else as text fields.
/// Only changed keys are handed to `save`.
struct KeyValueEditor: View {
    let values: JSON
    var hidden: Set<String> = []
    let save: (JSON) async -> String

    @State private var edits: [String: String] = [:]
    @State private var switches: [String: Bool] = [:]
    @State private var search = ""
    @State private var message: String?
    @State private var saving = false

    private var keys: [String] {
        values.keys.filter { !hidden.contains($0) && !(values[$0] is [Any]) && !(values[$0] is JSON) }
            .filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var changes: JSON {
        var c = JSON()
        for (k, v) in switches where v != bool(values[k]) { c[k] = v }
        for (k, v) in edits where v != str(values[k]) {
            if let n = values[k] as? NSNumber, !isJSONBool(n) {
                if let i = Int(v) { c[k] = i } else if let d = Double(v.replacingOccurrences(of: ",", with: ".")) { c[k] = d } else { c[k] = v }
            } else {
                c[k] = v
            }
        }
        return c
    }

    var body: some View {
        Section {
            ForEach(keys, id: \.self) { k in
                if isJSONBool(values[k]) {
                    Toggle(k, isOn: Binding(get: { switches[k] ?? bool(values[k]) }, set: { switches[k] = $0 }))
                        .font(.subheadline)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(k).font(.caption).foregroundStyle(.secondary)
                        TextField(k, text: Binding(get: { edits[k] ?? str(values[k]) }, set: { edits[k] = $0 }))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(values[k] is NSNumber ? .numbersAndPunctuation : .default)
                    }
                }
            }
        } header: {
            TextField(L("Search setting", "Einstellung suchen"), text: $search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textCase(nil)
        } footer: {
            if !changes.isEmpty {
                Button {
                    saving = true
                    Task {
                        message = await save(changes)
                        saving = false
                    }
                } label: {
                    Label(L("Save \(changes.count) change(s)", "\(changes.count) Änderung(en) speichern"), systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(saving)
                .padding(.top, 8)
            }
        }
        .messageAlert($message)
    }
}

/// Formats an ISO timestamp from the server ("2026-12-07T10:15:00") for display.
func dateText(_ v: Any?) -> String {
    guard let d = parseDate(v) else { return str(v) }
    return d.formatted(date: .abbreviated, time: .shortened)
}
