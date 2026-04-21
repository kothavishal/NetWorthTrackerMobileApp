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
}

@Model
class BalanceSnapshot {
    var id: UUID
    var balance: Double
    var date: Date
    var account: Account?

    init(balance: Double, date: Date) {
        self.id = UUID()
        self.balance = balance
        self.date = date
    }
}

@Model
class Account {
    var id: UUID
    var name: String
    var category: AccountCategory
    var principal: Double = 0
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade) var snapshots: [BalanceSnapshot]

    /// Most recent balance
    var balance: Double {
        snapshots.sorted { $0.date > $1.date }.first?.balance ?? 0
    }

    init(name: String, balance: Double, category: AccountCategory, principal: Double = 0, date: Date = Date()) {
        self.id = UUID()
        self.name = name
        self.category = category
        self.principal = principal
        self.createdAt = Date()
        self.updatedAt = Date()
        self.snapshots = [BalanceSnapshot(balance: balance, date: date)]
    }

    func addSnapshot(balance: Double, date: Date) {
        snapshots.append(BalanceSnapshot(balance: balance, date: date))
        updatedAt = Date()
    }

    var sortedSnapshots: [BalanceSnapshot] {
        snapshots.sorted { $0.date < $1.date }
    }

    /// Linked liability account (e.g. mortgage linked to a property)
    var linkedLiability: Account?

    /// Equity = this asset balance minus linked liability balance at each date
    func equityHistory(liability: Account) -> [(date: Date, equity: Double)] {
        let allDates = Set(
            snapshots.map { Calendar.current.startOfDay(for: $0.date) } +
            liability.snapshots.map { Calendar.current.startOfDay(for: $0.date) }
        ).sorted()

        return allDates.map { date in
            let assetBalance = sortedSnapshots
                .filter { Calendar.current.startOfDay(for: $0.date) <= date }
                .last?.balance ?? 0
            let liabilityBalance = liability.sortedSnapshots
                .filter { Calendar.current.startOfDay(for: $0.date) <= date }
                .last?.balance ?? 0
            return (date: date, equity: assetBalance - liabilityBalance)
        }
    }
}
