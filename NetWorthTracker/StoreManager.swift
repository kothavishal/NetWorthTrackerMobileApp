import StoreKit
import SwiftUI
import Combine

@MainActor
class StoreManager: ObservableObject {
    static let shared = StoreManager()

    @Published var isPremium: Bool
    @Published private(set) var subscriptionTier: SubscriptionTier
    @Published var products: [Product] = []
    @Published var purchaseError: String? = nil

    // Replace with your actual product IDs from App Store Connect
    static let premiumMonthlyID = "com.networthtracker.premium.monthly"
    static let premiumYearlyID = "com.networthtracker.premium.annual"
    static let premiumLifetimeID = "com.networthtracker.premium.lifetime"

    private var updateTask: Task<Void, Never>? = nil

    init() {
        self.isPremium = false
        self.subscriptionTier = .free
        updateTask = Task { await listenForTransactions() }
        Task { await loadProducts(); await updatePurchaseStatus() }
    }

    deinit {
        updateTask?.cancel()
    }

    // MARK: - Load Products

    @Published var isLoading = true

    func loadProducts() async {
        isLoading = true
        do {
            let ids = [Self.premiumMonthlyID, Self.premiumYearlyID, Self.premiumLifetimeID]
            let loaded = try await Product.products(for: ids).sorted { $0.price < $1.price }
            products = loaded
        } catch {
            purchaseError = "Unable to load subscription options right now."
        }
        isLoading = false
    }

    // MARK: - Purchase

    func purchase(_ product: Product) async {
        purchaseError = nil
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                await transaction.finish()
                await updatePurchaseStatus(source: .purchase(productID: transaction.productID))
            case .userCancelled:
                break
            case .pending:
                purchaseError = "Purchase is pending approval."
            @unknown default:
                purchaseError = "Purchase could not be completed."
            }
        } catch {
            purchaseError = "Purchase failed. Please try again."
        }
    }

    // MARK: - Restore

    func restore() async {
        do {
            try await AppStore.sync()
        } catch {
            purchaseError = "Unable to restore purchases right now."
            return
        }
        await updatePurchaseStatus(source: .restore)
    }

    // MARK: - Check Status

    func updatePurchaseStatus(source: PurchaseStatusSource = .refresh) async {
        let previousTier = subscriptionTier
        var highestTier: SubscriptionTier = .free

        for await result in Transaction.currentEntitlements {
            if let transaction = try? checkVerified(result) {
                let tier = subscriptionTier(for: transaction.productID)
                if tier.priority > highestTier.priority {
                    highestTier = tier
                }
            }
        }

        subscriptionTier = highestTier
        isPremium = highestTier != .free
        AnalyticsService.shared.syncSubscriptionTier(highestTier)

        if case .purchase(let purchasedProductID) = source {
            let purchasedTier = subscriptionTier(for: purchasedProductID)
            if purchasedTier != .free && previousTier != highestTier && purchasedTier == highestTier {
                AnalyticsService.shared.logSubscriptionStarted(highestTier)
            }
        }
    }

    // MARK: - Listen for Transactions

    private func listenForTransactions() async {
        for await result in Transaction.updates {
            if let transaction = try? checkVerified(result) {
                await transaction.finish()
                await updatePurchaseStatus(source: .refresh)
            }
        }
    }

    private func subscriptionTier(for productID: String) -> SubscriptionTier {
        switch productID {
        case Self.premiumMonthlyID:
            return .monthly
        case Self.premiumYearlyID:
            return .annual
        case Self.premiumLifetimeID:
            return .lifetime
        default:
            return .free
        }
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw StoreError.failedVerification
        case .verified(let safe):
            return safe
        }
    }

    enum StoreError: Error {
        case failedVerification
    }

    enum PurchaseStatusSource {
        case refresh
        case restore
        case purchase(productID: String)
    }
}

private extension SubscriptionTier {
    var priority: Int {
        switch self {
        case .free: return 0
        case .monthly: return 1
        case .annual: return 2
        case .lifetime: return 3
        }
    }
}
