import SwiftData
import Foundation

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
    case otherLiability = "Other Liability"

    var isAsset: Bool {
        switch self {
        case .cash, .stocks, .property, .realEstate, .vehicle, .crypto, .hsa, .retirement401k, .plan529:
            return true
        case .creditCard, .loan, .mortgage, .otherLiability:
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
        case .otherLiability: return "📉"
        }
    }

    /// Whether this category supports benchmark comparison (investment-type assets only)
    var supportsBenchmark: Bool {
        switch self {
        case .stocks, .crypto, .retirement401k, .plan529:
            return true
        case .cash, .property, .realEstate, .vehicle, .hsa, .creditCard, .loan, .mortgage, .otherLiability:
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
        case .mortgage, .loan, .creditCard:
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
    /// Amount of stocks/crypto purchased since last entry
    var bought: Double = 0
    /// Amount of stocks/crypto sold since last entry
    var sold: Double = 0

    init(balance: Double, date: Date,
         contribution: Double = 0,
         payment: Double = 0,
         extraPrincipal: Double = 0,
         propertyTax: Double = 0,
         bought: Double = 0,
         sold: Double = 0) {
        self.id = UUID()
        self.balance = balance
        self.date = date
        self.contribution = contribution
        self.payment = payment
        self.extraPrincipal = extraPrincipal
        self.propertyTax = propertyTax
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
        snapshots.sorted { $0.date > $1.date }.first?.balance ?? 0
    }

    init(name: String, balance: Double, category: AccountCategory, principal: Double = 0, owner: String = "", date: Date = Date()) {
        self.id = UUID()
        self.name = name
        self.owner = owner
        self.category = category
        self.principal = principal
        self.createdAt = Date()
        self.updatedAt = Date()
        self.snapshots = [BalanceSnapshot(balance: balance, date: date)]
    }

    func addSnapshot(balance: Double, date: Date,
                     contribution: Double = 0,
                     payment: Double = 0,
                     extraPrincipal: Double = 0,
                     propertyTax: Double = 0,
                     bought: Double = 0,
                     sold: Double = 0) {
        snapshots.append(BalanceSnapshot(
            balance: balance,
            date: date,
            contribution: contribution,
            payment: payment,
            extraPrincipal: extraPrincipal,
            propertyTax: propertyTax,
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
        let allDates = Set(
            snapshots.map { Calendar.current.startOfDay(for: $0.date) } +
            liabilities.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } }
        ).sorted()

        // Pre-sort once
        let assetSorted = sortedSnapshots
        let liabilitySorted = liabilities.map { $0.sortedSnapshots }

        return allDates.map { date in
            var assetBalance = 0.0
            for s in assetSorted {
                if Calendar.current.startOfDay(for: s.date) <= date { assetBalance = s.balance }
                else { break }
            }
            var totalLiability = 0.0
            for sorted in liabilitySorted {
                var bal = 0.0
                for s in sorted {
                    if Calendar.current.startOfDay(for: s.date) <= date { bal = s.balance }
                    else { break }
                }
                totalLiability += bal
            }
            return (date: date, equity: assetBalance - totalLiability)
        }
    }

    /// Equity = this asset balance minus linked liability balance at each date (legacy single)
    func equityHistory(liability: Account) -> [(date: Date, equity: Double)] {
        equityHistory(liabilities: [liability])
    }
}
