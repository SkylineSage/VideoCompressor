import Foundation
import Observation
import StoreKit

enum PaywallReason: String, Identifiable {
    case upgrade
    case batch
    case targetSize
    case dailyLimit

    var id: String { rawValue }
}

/// Isolated from the export code: only the view model consults it before starting work.
@MainActor
@Observable
final class EntitlementService {
    enum ProductID {
        static let monthly = "com.jack.VideoCompressor.pro.monthly"
        static let yearly = "com.jack.VideoCompressor.pro.yearly"
        static let lifetime = "com.jack.VideoCompressor.pro.lifetime"
        static let all = [yearly, monthly, lifetime]
    }

    /// Free exports per calendar day for single-video preset exports.
    static let freeDailyLimit = 3

    private(set) var isPro = false
    private(set) var products: [Product] = []
    private(set) var isLoadingProducts = false
    private(set) var isPurchasing = false
    private(set) var freeExportsUsedToday = 0

    private let defaults: UserDefaults
    private var updatesTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        freeExportsUsedToday = storedUsage()
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case let .verified(transaction) = update {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
    }

    var freeExportsRemaining: Int {
        max(0, Self.freeDailyLimit - freeExportsUsedToday)
    }

    // MARK: Usage

    func recordExports(_ count: Int = 1) {
        guard !isPro, count > 0 else { return }
        freeExportsUsedToday = storedUsage() + count
        defaults.set(freeExportsUsedToday, forKey: "freeExports.count")
        defaults.set(Self.dayKey(), forKey: "freeExports.day")
    }

    private func storedUsage() -> Int {
        defaults.string(forKey: "freeExports.day") == Self.dayKey() ? defaults.integer(forKey: "freeExports.count") : 0
    }

    private static func dayKey(_ date: Date = Date()) -> String {
        date.formatted(.iso8601.year().month().day())
    }

    // MARK: Store

    func refresh() async {
        freeExportsUsedToday = storedUsage()
        await loadProducts()
        await refreshEntitlements()
    }

    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        let loaded = (try? await Product.products(for: ProductID.all)) ?? []
        products = ProductID.all.compactMap { id in loaded.first { $0.id == id } }
    }

    func refreshEntitlements() async {
        var pro = false
        for await result in Transaction.currentEntitlements {
            if case let .verified(transaction) = result,
               ProductID.all.contains(transaction.productID),
               transaction.revocationDate == nil {
                pro = true
            }
        }
        isPro = pro
    }

    /// Returns true when the purchase completed and unlocked Pro.
    @discardableResult
    func purchase(_ product: Product) async throws -> Bool {
        isPurchasing = true
        defer { isPurchasing = false }
        switch try await product.purchase() {
        case let .success(verification):
            guard case let .verified(transaction) = verification else { return false }
            await transaction.finish()
            await refreshEntitlements()
            return isPro
        case .userCancelled, .pending:
            return false
        @unknown default:
            return false
        }
    }

    func restore() async throws {
        try await AppStore.sync()
        await refreshEntitlements()
    }
}
