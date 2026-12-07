import StoreKit
import SwiftUI

/// Shows `content` with Pro, otherwise the paywall.
struct ProGate<Content: View>: View {
    @EnvironmentObject var store: Store
    let feature: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        if store.isPro {
            content()
        } else {
            PaywallView(feature: feature)
        }
    }
}

struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.caption2.weight(.heavy))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Brand.gold, in: Capsule())
            .foregroundStyle(Brand.background)
    }
}

/// Purchase page. Apple requires: price and period visible, restore button, links to terms and privacy policy.
struct PaywallView: View {
    @EnvironmentObject var store: Store
    var feature: String? = nil

    // TODO before App Store release: real pages (see plan, phase 7)
    private let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private let privacyURL = URL(string: "https://github.com/lucal2211/Nightwish-Servermanager")!

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Image("Logo").resizable().scaledToFit().frame(width: 80, height: 80).clipShape(Circle())
                    HStack(spacing: 6) { Text("Nightwish").font(.title2.bold()); ProBadge() }
                    if let f = feature {
                        Text(L("Unlock \(f) and everything else with Pro.", "Schalte \(f) und alles andere mit Pro frei."))
                            .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 24)

                VStack(alignment: .leading, spacing: 10) {
                    benefit("person.2", L("Players: kick, ban, messages", "Spieler: kicken, bannen, Nachrichten"))
                    benefit("terminal", L("Live console and commands", "Live-Konsole und Befehle"))
                    benefit("externaldrive", L("Backups: create and restore", "Backups anlegen und wiederherstellen"))
                    benefit("slider.horizontal.3", L("Server settings, mods and files", "Server-Einstellungen, Mods und Dateien"))
                    benefit("chart.xyaxis.line", L("Dashboard with load and history", "Übersicht mit Auslastung und Verlauf"))
                    benefit("bell.badge", L("Push notifications (coming soon)", "Push-Mitteilungen (bald)"))
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.card, in: RoundedRectangle(cornerRadius: 14))

                if store.products.isEmpty {
                    if store.loaded {
                        Text(L("Purchases are not available right now.", "Käufe sind gerade nicht verfügbar."))
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                }
                ForEach(store.products, id: \.id) { p in
                    Button { Task { await store.purchase(p) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.displayName).font(.headline)
                                Text(p.periodText).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(p.displayPrice).font(.headline)
                        }
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.busy)
                }

                Button(L("Restore purchases", "Käufe wiederherstellen")) { Task { await store.restore() } }
                    .disabled(store.busy)

                Text(L("Subscriptions renew automatically until cancelled at least 24 hours before the end of the period. Manage or cancel them in the App Store settings of your Apple ID. Starting, stopping and restarting servers stays free.",
                       "Abos verlängern sich automatisch, wenn sie nicht spätestens 24 Stunden vor Ablauf gekündigt werden. Verwalten und kündigen kannst du sie in den App-Store-Einstellungen deiner Apple-ID. Server starten, stoppen und neu starten bleibt kostenlos."))
                    .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)

                HStack(spacing: 16) {
                    Link(L("Terms of Use", "Nutzungsbedingungen"), destination: termsURL)
                    Link(L("Privacy Policy", "Datenschutz"), destination: privacyURL)
                }
                .font(.caption)
            }
            .padding()
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .overlay { if store.busy { ProgressView().controlSize(.large) } }
        .alert(store.errorText ?? "", isPresented: Binding(get: { store.errorText != nil }, set: { if !$0 { store.errorText = nil } })) { Button("OK") {} }
    }

    private func benefit(_ icon: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: icon).foregroundStyle(Brand.gold) }
    }
}
