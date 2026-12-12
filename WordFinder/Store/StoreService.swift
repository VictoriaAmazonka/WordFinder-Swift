import Foundation
import Observation
import StoreKit

/// StoreKit 2 replacement for `LicenseService`.
///
/// Uses the same product ID, so `Transaction.currentEntitlements` returns purchases made by the
/// MAUI app (they are the same App Store transactions), including Family Sharing purchases.
/// `IsPro` in `UserDefaults` stays as a cache so Premium is available instantly at launch.
@Observable
final class StoreService {
    static let premiumID = "com.seniuk.wordfinder.premium"
    private static let isProKey = "IsPro"

    enum Status: Equatable {
        case idle
        case loading
        case purchasing
        case pending
        case succeeded
        case restored
        case nothingToRestore
        case failed(String)
    }

    private(set) var isPro: Bool
    private(set) var product: Product?
    private(set) var status: Status = .idle

    var displayPrice: String? { product?.displayPrice }
    var isWorking: Bool { status == .purchasing || status == .loading }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let analytics: any AnalyticsService
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, analytics: any AnalyticsService) {
        self.defaults = defaults
        self.analytics = analytics
        isPro = defaults.bool(forKey: Self.isProKey)

        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                await self?.handle(update)
            }
        }
        Task {
            await refreshEntitlements()
            await loadProduct()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func loadProduct() async {
        guard product == nil else { return }
        do {
            product = try await Product.products(for: [Self.premiumID]).first
        } catch {
            // Shown as "price unavailable"; purchase retries the load.
        }
    }

    func purchase(source: PaywallSource) async {
        guard !isPro, !isWorking else { return }
        analytics.track(.purchaseStarted(source: source))

        if product == nil {
            status = .loading
            await loadProduct()
        }
        guard let product else {
            status = .failed(L10n.storeUnavailable)
            analytics.track(.purchaseFailed(reason: "product_unavailable"))
            return
        }

        status = .purchasing
        do {
            switch try await product.purchase() {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    grant()
                    status = .succeeded
                    analytics.track(.purchaseSucceeded)
                case .unverified(_, let error):
                    status = .failed(error.localizedDescription)
                    analytics.track(.purchaseFailed(reason: "unverified"))
                }
            case .pending:
                // Ask to Buy or a payment that needs extra action. Transaction.updates delivers the result.
                status = .pending
                analytics.track(.purchasePending)
            case .userCancelled:
                status = .idle
                analytics.track(.purchaseCancelled)
            @unknown default:
                status = .idle
            }
        } catch {
            status = .failed(error.localizedDescription)
            analytics.track(.purchaseFailed(reason: String(describing: error)))
        }
    }

    func restore() async {
        guard !isWorking else { return }
        analytics.track(.restoreStarted)
        status = .loading
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            status = .idle
            return
        } catch {
            // Still check local entitlements below; they may already be there.
        }
        await refreshEntitlements()
        if isPro {
            status = .restored
            analytics.track(.restoreSucceeded)
        } else {
            status = .nothingToRestore
            analytics.track(.restoreFoundNothing)
        }
    }

    func clearStatus() {
        if !isWorking { status = .idle }
    }

    /// Grants Premium for any verified, unrevoked entitlement. Removes it only on an explicit
    /// refund or revocation, so a missing network or a slow sync never locks out a paying player.
    func refreshEntitlements() async {
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.premiumID,
               transaction.revocationDate == nil {
                grant()
                return
            }
        }
        if isPro, let latest = await Transaction.latest(for: Self.premiumID),
           case .verified(let transaction) = latest,
           transaction.revocationDate != nil {
            revoke()
        }
    }

    // MARK: - Private

    private func handle(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result, transaction.productID == Self.premiumID else { return }
        if transaction.revocationDate != nil {
            revoke()
        } else {
            grant()
            if status == .pending { status = .succeeded }
        }
        await transaction.finish()
    }

    private func grant() {
        guard !isPro else { return }
        isPro = true
        defaults.set(true, forKey: Self.isProKey)
    }

    private func revoke() {
        guard isPro else { return }
        isPro = false
        defaults.set(false, forKey: Self.isProKey)
        analytics.track(.entitlementRevoked)
    }
}
