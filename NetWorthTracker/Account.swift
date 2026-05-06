import SwiftData
import Foundation

struct SnapshotTimeline {
    typealias Point = (date: Date, balance: Double)

    static func sortedPoints(from snapshots: [BalanceSnapshot]) -> [Point] {
        snapshots
            .sorted { $0.date < $1.date }
            .map { (Calendar.current.startOfDay(for: $0.date), $0.balance) }
    }

    static func aggregateHistory(series: [[Point]], weights: [Double]) -> [(date: Date, total: Double)] {
        guard !series.isEmpty, series.count == weights.count else { return [] }

        let allDates = Array(Set(series.flatMap { $0.map(\.date) })).sorted()
        guard !allDates.isEmpty else { return [] }

        var indices = Array(repeating: 0, count: series.count)
        var currentBalances = Array(repeating: 0.0, count: series.count)
        var history: [(date: Date, total: Double)] = []
        history.reserveCapacity(allDates.count)

        for date in allDates {
            var total = 0.0

            for seriesIndex in series.indices {
                let points = series[seriesIndex]
                while indices[seriesIndex] < points.count, points[indices[seriesIndex]].date <= date {
                    currentBalances[seriesIndex] = points[indices[seriesIndex]].balance
                    indices[seriesIndex] += 1
                }
                total += currentBalances[seriesIndex] * weights[seriesIndex]
            }

            history.append((date: date, total: total))
        }

        return history
    }
}

enum AccountCategory: String, Codable, CaseIterable {
    // Assets
    case cash = "Cash"
    case stocks = "Stocks"
    case property = "Property"
    case realEstate = "Real Estate"
    case vehicle = "Vehicle"
    case crypto = "Crypto"
    case hsa = "HSA"
    case retirement401k = "401k"
    case plan529 = "529"
    // Liabilities
    case creditCard = "Credit Card"
    case loan = "Loan"
    case mortgage = "Mortgage"
    case heloc = "HELOC"
    case otherLiability = "Other Liability"

    var isAsset: Bool {
        switch self {
        case .cash, .stocks, .property, .realEstate, .vehicle, .crypto, .hsa, .retirement401k, .plan529:
            return true
        case .creditCard, .loan, .mortgage, .heloc, .otherLiability:
            return false
        }
    }

    var emoji: String {
        switch self {
        case .cash: return "💵"
        case .stocks: return "📈"
        case .property: return "🏡"
        case .realEstate: return "🏠"
        case .vehicle: return "🚗"
        case .crypto: return "₿"
        case .hsa: return "🏥"
        case .retirement401k: return "🏦"
        case .plan529: return "🎓"
        case .creditCard: return "💳"
        case .loan: return "📋"
        case .mortgage: return "🔑"
        case .heloc: return "🏦"
        case .otherLiability: return "📉"
        }
    }

    /// Whether this category supports benchmark comparison (investment-type assets only)
    var supportsBenchmark: Bool {
        switch self {
        case .stocks, .crypto, .retirement401k, .plan529:
            return true
        case .cash, .property, .realEstate, .vehicle, .hsa, .creditCard, .loan, .mortgage, .heloc, .otherLiability:
            return false
        }
    }

    /// Fields this category supports for cash-flow tracking on snapshots
    struct FlowFields {
        let showsContribution: Bool
        let showsPayment: Bool
        let showsBuySell: Bool
        let showsPropertyTax: Bool

        init(showsContribution: Bool = false,
             showsPayment: Bool = false,
             showsBuySell: Bool = false,
             showsPropertyTax: Bool = false) {
            self.showsContribution = showsContribution
            self.showsPayment = showsPayment
            self.showsBuySell = showsBuySell
            self.showsPropertyTax = showsPropertyTax
        }
    }

    var flowFields: FlowFields {
        switch self {
        case .retirement401k, .plan529, .hsa:
            return FlowFields(showsContribution: true)
        case .stocks, .crypto:
            return FlowFields(showsBuySell: true)
        case .mortgage, .loan, .creditCard, .heloc:
            return FlowFields(showsPayment: true)
        case .property, .realEstate:
            return FlowFields(showsPropertyTax: true)
        default:
            return FlowFields()
        }
    }

    /// Whether this asset type can have a linked liability (loan/mortgage)
    var canLinkLiability: Bool {
        switch self {
        case .property, .realEstate, .vehicle, .retirement401k:
            return true
        default:
            return false
        }
    }

    /// Display label for the "principal" field — contextual per category
    /// (e.g. "Down Payment" for property/vehicle, "Principal" for others)
    var principalLabel: String {
        switch self {
        case .property, .realEstate, .vehicle:
            return "Down Payment"
        default:
            return "Principal"
        }
    }

    /// Display label for the monthly `payment` field on snapshots.
    /// For HELOC we ask for interest only (simpler math, user-friendly).
    var paymentLabel: String {
        switch self {
        case .heloc: return "Monthly interest"
        default:     return "Monthly payment"
        }
    }

    /// Helper text shown as the payment section footer
    var paymentFooter: String {
        switch self {
        case .heloc:
            return "Interest paid on the HELOC since the last entry. Principal paydown is tracked automatically via balance changes."
        default:
            return "Regular monthly payment plus any extra principal you paid."
        }
    }

    /// Whether the snapshot form should show the "Extra principal" field.
    /// Hidden for HELOC to keep the entry simple (interest only).
    var showsExtraPrincipalField: Bool {
        self != .heloc
    }

    /// Whether add/edit UI and cost-basis comparisons use account `principal`.
    /// Shown for "Down Payment" style assets (property, real estate, vehicle).
    /// Investment accounts (401k, 529, HSA, stocks, crypto) use Total Contributed
    /// derived from snapshots instead. Other assets (cash) and all liabilities
    /// use snapshots only — no principal field.
    var showsPrincipalField: Bool {
        switch self {
        case .property, .realEstate, .vehicle:
            return true
        case .cash, .stocks, .crypto, .hsa, .retirement401k, .plan529,
             .creditCard, .loan, .mortgage, .heloc, .otherLiability:
            return false
        }
    }

    /// Balance-history “vs” menu options; hides Principal/Cost when this category has no stored cost basis.
    var comparisonPeriodsForAccountHistory: [ComparisonPeriod] {
        if showsPrincipalField {
            return ComparisonPeriod.accountComparisonCases
        }
        return ComparisonPeriod.accountComparisonCases.filter { $0 != .principal }
    }
}

/// Primary residence vs investment property; stored only for **Property** category accounts.
enum PropertySubtype: String, Codable, CaseIterable, Identifiable {
    case primary = "Primary"
    case investment = "Investment"
    var id: String { rawValue }
}

@Model
class BalanceSnapshot {
    var id: UUID
    var balance: Double
    var date: Date
    var account: Account?

    // Optional cash-flow context for richer tracking
    /// Contribution into retirement/education accounts (401k, 529, HSA)
    var contribution: Double = 0
    /// Mortgage payment (or payment for any liability)
    var payment: Double = 0
    /// Extra principal paid on top of the regular payment (mortgage/loan)
    var extraPrincipal: Double = 0
    /// Property tax paid since the last entry (property/real estate)
    var propertyTax: Double = 0
    /// Other costs since the last entry (insurance, HOA, maintenance) — property/real estate
    var otherCosts: Double = 0
    /// Rent received since the last entry — investment property only
    var rentReceived: Double = 0
    /// Amount of stocks/crypto purchased since last entry
    var bought: Double = 0
    /// Amount of stocks/crypto sold since last entry
    var sold: Double = 0

    init(balance: Double, date: Date,
         contribution: Double = 0,
         payment: Double = 0,
         extraPrincipal: Double = 0,
         propertyTax: Double = 0,
         otherCosts: Double = 0,
         rentReceived: Double = 0,
         bought: Double = 0,
         sold: Double = 0) {
        self.id = UUID()
        self.balance = balance
        self.date = date
        self.contribution = contribution
        self.payment = payment
        self.extraPrincipal = extraPrincipal
        self.propertyTax = propertyTax
        self.otherCosts = otherCosts
        self.rentReceived = rentReceived
        self.bought = bought
        self.sold = sold
    }
}

@Model
class Account {
    var id: UUID
    var name: String
    var owner: String = ""
    var category: AccountCategory
    /// When `category == .property`, distinguishes primary home vs investment property. Empty or invalid reads as Primary.
    var propertySubtypeRaw: String = ""
    /// Date the property subtype changed (e.g. primary → investment).
    /// When set, snapshots before this date are treated as the OPPOSITE of
    /// the current subtype; snapshots on/after this date use the current subtype.
    /// nil means the current subtype applies uniformly across all history.
    var subtypeChangedDate: Date? = nil
    /// For asset accounts only. This value is ignored for liabilities such as mortgage and loan accounts.
    var principal: Double = 0
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade) var snapshots: [BalanceSnapshot]

    /// Parsed list of owners (supports joint accounts with comma-separated names)
    var owners: [String] {
        owner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// True if this account has multiple owners (joint)
    var isJoint: Bool { owners.count > 1 }

    /// Check if a specific person is an owner of this account
    func isOwnedBy(_ name: String) -> Bool {
        owners.contains(name)
    }

    /// The share of this account's balance for a specific owner (equal split for joint)
    func ownerShare(for name: String) -> Double {
        guard isOwnedBy(name) else { return 0 }
        return 1.0 / Double(max(1, owners.count))
    }

    /// Display string for owners
    var ownerDisplay: String {
        if owners.isEmpty { return "" }
        if isJoint { return owners.joined(separator: " & ") }
        return owners.first ?? ""
    }

    /// Most recent balance
    var balance: Double {
        latestSnapshot?.balance ?? 0
    }

    var latestSnapshot: BalanceSnapshot? {
        snapshots.max { $0.date < $1.date }
    }

    init(name: String, balance: Double, category: AccountCategory, principal: Double = 0, owner: String = "", date: Date = Date(), propertySubtypeRaw: String = "") {
        self.id = UUID()
        self.name = name
        self.owner = owner
        self.category = category
        self.propertySubtypeRaw = propertySubtypeRaw
        self.principal = principal
        self.createdAt = Date()
        self.updatedAt = Date()
        self.snapshots = [BalanceSnapshot(balance: balance, date: date)]
    }

    var resolvedPropertySubtype: PropertySubtype {
        guard category == .property else { return .primary }
        return PropertySubtype(rawValue: propertySubtypeRaw) ?? .primary
    }

    /// Returns the subtype that was in effect on a given date.
    /// If no `subtypeChangedDate` is set, this returns the current subtype.
    /// If set, dates before return the OPPOSITE subtype; dates on/after
    /// return the current one.
    func propertySubtype(on date: Date) -> PropertySubtype {
        guard category == .property else { return .primary }
        let current = resolvedPropertySubtype
        guard let cutoff = subtypeChangedDate else { return current }
        let day = Calendar.current.startOfDay(for: date)
        let cutoffDay = Calendar.current.startOfDay(for: cutoff)
        if day < cutoffDay {
            return current == .primary ? .investment : .primary
        }
        return current
    }

    /// Whether this account should collect "rent received" on snapshots.
    /// For accounts with a conversion date, this returns true if ANY period
    /// in the account's history is an investment property — so the field is
    /// available when entering snapshots in that period.
    /// Callers that want a per-snapshot check should use `collectsRentReceived(on:)`.
    var collectsRentReceived: Bool {
        guard category == .property else { return false }
        if resolvedPropertySubtype == .investment { return true }
        // Current is primary, but if a change date is set with past snapshots
        // having been investment, we still need to show the field for those.
        return subtypeChangedDate != nil
    }

    /// Whether this account collected rent on a specific date.
    func collectsRentReceived(on date: Date) -> Bool {
        category == .property && propertySubtype(on: date) == .investment
    }

    func addSnapshot(balance: Double, date: Date,
                     contribution: Double = 0,
                     payment: Double = 0,
                     extraPrincipal: Double = 0,
                     propertyTax: Double = 0,
                     otherCosts: Double = 0,
                     rentReceived: Double = 0,
                     bought: Double = 0,
                     sold: Double = 0) {
        snapshots.append(BalanceSnapshot(
            balance: balance,
            date: date,
            contribution: contribution,
            payment: payment,
            extraPrincipal: extraPrincipal,
            propertyTax: propertyTax,
            otherCosts: otherCosts,
            rentReceived: rentReceived,
            bought: bought,
            sold: sold
        ))
        updatedAt = Date()
    }

    var sortedSnapshots: [BalanceSnapshot] {
        snapshots.sorted { $0.date < $1.date }
    }

    /// Linked liability account (e.g. mortgage linked to a property) — legacy single link
    var linkedLiability: Account?

    /// Comma-separated IDs of linked liability accounts (supports multiple)
    var linkedLiabilityIds: String = ""

    /// Parse linked liability IDs
    var linkedLiabilityIdList: [UUID] {
        linkedLiabilityIds.split(separator: ",")
            .compactMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) }
    }

    /// Set linked liability IDs from a list
    func setLinkedLiabilities(_ ids: [UUID]) {
        linkedLiabilityIds = ids.map(\.uuidString).joined(separator: ",")
    }

    /// Equity = this asset balance minus all linked liability balances at each date
    func equityHistory(liabilities: [Account]) -> [(date: Date, equity: Double)] {
        let assetSeries = SnapshotTimeline.sortedPoints(from: snapshots)
        let liabilitySeries = liabilities.map { SnapshotTimeline.sortedPoints(from: $0.snapshots) }
        let combined = SnapshotTimeline.aggregateHistory(
            series: [assetSeries] + liabilitySeries,
            weights: [1.0] + Array(repeating: -1.0, count: liabilitySeries.count)
        )
        return combined.map { (date: $0.date, equity: $0.total) }
    }

    /// Equity = this asset balance minus linked liability balance at each date (legacy single)
    func equityHistory(liability: Account) -> [(date: Date, equity: Double)] {
        equityHistory(liabilities: [liability])
    }

    /// Principal included in net-principal, cost comparisons, and `totalCashInvested`. Always zero for mortgage, loan, and heloc.
    var trackedPrincipal: Double {
        category.showsPrincipalField ? principal : 0
    }

    /**
     Invested / cost basis for this account only (not linked liabilities).

     - For HELOC accounts:
       Invested = sum of `payment` values across snapshots (the user enters
       monthly interest directly, so we just add them up). Principal paydown
       on a HELOC isn't an outlay — it's cash moving within equity — so it's
       excluded automatically.

     - For all other categories:
       Behaves as before, returning the tracked principal amount.
    */
    var totalCashInvested: Double {
        if category == .heloc {
            return snapshots.reduce(0.0) { $0 + $1.payment }
        } else {
            return trackedPrincipal
        }
    }
}

/*
 Note to maintainers:
 The invested calculation should always include only the asset account's own principal.
 Linked liabilities' principal amounts must NOT be included in invested totals to avoid
 inflating invested capital with debt amounts. If adding or modifying invested-like calculations,
 ensure this logic remains clear and enforced.

 Accounts whose category omits `showsPrincipalField` do not collect principal in the UI and exclude stored principal from totals via `trackedPrincipal`.

 HELOC note: only the interest portion of each payment counts as "invested" outlay.
 The principal-paydown portion is cash moving within equity (the asset offsets the debt),
 not a real outflow. See `Account.totalCashInvested` and
 `EquityDetailView.cashFlowContributions` for the implementation.
*/
