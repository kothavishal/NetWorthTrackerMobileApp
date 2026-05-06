import Foundation

enum ComparisonPeriod: String, CaseIterable {
    case previousEntry = "Prev Entry"
    case initialValue = "Initial Value"
    case principal = "Principal"
    case lastMonth = "Last Month"
    case lastQuarter = "Last Quarter"
    case ytd = "YTD"
    case lastYear = "Last Year"
    case customDate = "Custom Date"

    var shortLabel: String {
        switch self {
        case .previousEntry: return "Prev"
        case .initialValue:  return "Init"
        case .principal:     return "Cost"
        case .lastMonth:     return "1M"
        case .lastQuarter:   return "3M"
        case .ytd:           return "YTD"
        case .lastYear:      return "1Y"
        case .customDate:    return "Custom"
        }
    }

    /// Whether this comparison period is available for free users
    var isFree: Bool {
        switch self {
        case .previousEntry, .initialValue, .principal:
            return true
        default:
            return false
        }
    }

    static var freeComparisonCases: [ComparisonPeriod] {
        [.previousEntry, .initialValue, .principal]
    }

    static var accountComparisonCases: [ComparisonPeriod] {
        [.previousEntry, .initialValue, .principal, .lastMonth, .lastQuarter, .ytd, .lastYear, .customDate]
    }

    static var dashboardComparisonCases: [ComparisonPeriod] {
        [.previousEntry, .initialValue, .principal, .lastMonth, .lastQuarter, .ytd, .lastYear, .customDate]
    }

    /// Net-worth–level comparison options. Principal isn't a meaningful
    /// reference for aggregate net worth, so it's excluded.
    static var netWorthComparisonCases: [ComparisonPeriod] {
        [.previousEntry, .initialValue, .lastMonth, .lastQuarter, .ytd, .lastYear, .customDate]
    }

    /// Find the reference value to compare against from a list of snapshots
    func referenceBalance(for snapshot: BalanceSnapshot, in snapshots: [BalanceSnapshot], customDate: Date? = nil) -> Double? {
        guard let idx = snapshots.firstIndex(where: { $0.id == snapshot.id }) else { return nil }

        switch self {
        case .previousEntry:
            guard idx > 0 else { return nil }
            return snapshots[idx - 1].balance

        case .initialValue:
            guard idx > 0 else { return nil }
            return snapshots.first!.balance

        case .principal:
            return nil

        case .lastMonth:
            let refDate = Calendar.current.date(byAdding: .month, value: -1, to: snapshot.date)!
            return snapshots.last(where: { $0.date <= refDate })?.balance

        case .lastQuarter:
            let refDate = Calendar.current.date(byAdding: .month, value: -3, to: snapshot.date)!
            return snapshots.last(where: { $0.date <= refDate })?.balance

        case .ytd:
            let startOfYear = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: snapshot.date))!
            return snapshots.last(where: { $0.date <= startOfYear })?.balance

        case .lastYear:
            let refDate = Calendar.current.date(byAdding: .year, value: -1, to: snapshot.date)!
            return snapshots.last(where: { $0.date <= refDate })?.balance

        case .customDate:
            guard let customDate else { return nil }
            return snapshots.last(where: { $0.date <= customDate })?.balance
        }
    }

    /// Compute change label and positive/negative for any balance diff
    func changeLabel(current: Double, reference: Double, isLiability: Bool) -> (label: String, positive: Bool) {
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let isPositive = isLiability ? diff <= 0 : diff >= 0
        let displayDiff = isLiability ? -diff : diff
        let sign = displayDiff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(displayDiff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(pct)))%)",
            positive: isPositive
        )
    }
}
