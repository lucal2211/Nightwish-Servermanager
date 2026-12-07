import StoreKit
import SwiftUI

/// "Pro" unlock via StoreKit 2. Free: server list with start / stop / restart. Pro: everything else.
/// Purchases are checked on the device with Apple's signed transactions; the backend is not involved.
@MainActor
final class Store: ObservableObject {
    static let monthly = "de.lucania.nightwish.pro.monthly"
    static let yearly = "de.lucania.nightwish.pro.yearly"
    static let lifetime = "de.lucania.nightwish.pro.lifetime"
    static let productIDs = [monthly, yearly, lifetime]

    @Published private(set) var products: [Product] = []
    /// True when a verified Pro purchase or active subscription exists.
    @Published private(set) var ownsPro = false
    /// Developer switch, only in Debug builds (started from Xcode); never part of an App Store build.
    @Published var debugPro = UserDefaults.standard.bool(forKey: "debugPro") {
        didSet { UserDefaults.standard.set(debugPro, forKey: "debugPro") }
    }

    var isPro: Bool {
        #if DEBUG
        return ownsPro || debugPro
        #else
        return ownsPro
        #endif
    }
    @Published private(set) var busy = false
    @Published private(set) var loaded = false
    @Published var errorText: String?

    private var updatesTask: Task<Void, Never>?

    init() {
        // Transactions that finish outside the app (renewals, Ask to Buy, purchases on another device)
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refreshEntitlements()
            }
        }
        Task { [weak self] in
            await self?.loadProducts()
            await self?.refreshEntitlements()
        }
    }

    func loadProducts() async {
        do {
            let order = Self.productIDs
            products = try await Product.products(for: order).sorted {
                (order.firstIndex(of: $0.id) ?? 0) < (order.firstIndex(of: $1.id) ?? 0)
            }
        } catch {
            errorText = error.localizedDescription
        }
        loaded = true
    }

    func refreshEntitlements() async {
        var pro = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, Self.productIDs.contains(t.productID), t.revocationDate == nil {
                pro = true
            }
        }
        ownsPro = pro
    }

    func purchase(_ product: Product) async {
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let t) = verification {
                    await t.finish()
                    await refreshEntitlements()
                } else {
                    errorText = L("The purchase could not be verified.", "Der Kauf konnte nicht bestätigt werden.")
                }
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    func restore() async {
        busy = true
        defer { busy = false }
        do { try await AppStore.sync() } catch { errorText = error.localizedDescription }
        await refreshEntitlements()
        if !ownsPro { errorText = L("No purchase found for this Apple ID.", "Für diese Apple-ID wurde kein Kauf gefunden.") }
    }
}

extension Product {
    /// "per month", "per year" or empty for one-time purchases.
    var periodText: String {
        guard let p = subscription?.subscriptionPeriod else { return L("one-time purchase", "Einmalkauf") }
        switch p.unit {
        case .month: return p.value == 1 ? L("per month", "pro Monat") : L("every \(p.value) months", "alle \(p.value) Monate")
        case .year: return p.value == 1 ? L("per year", "pro Jahr") : L("every \(p.value) years", "alle \(p.value) Jahre")
        case .week: return L("per week", "pro Woche")
        case .day: return L("per day", "pro Tag")
        @unknown default: return ""
        }
    }
}
