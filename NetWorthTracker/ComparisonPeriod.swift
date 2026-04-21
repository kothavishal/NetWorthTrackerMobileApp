import Foundation

enum ComparisonPeriod: String, CaseIterable {
    case previousEntry = "Prev Entry"
    case initialValue = "Initial Value"
    case principal = "Principal"
    case lastMonth = "Last Month"
    case lastQuarter = "Last Quarter"
    case ytd = "YTD"
    case lastYear = "Last Year"

    static var accountComparisonCases: [ComparisonPeriod] {
        [.previousEntry, .initialValue, .principal, .lastMonth, .lastQuarter, .ytd, .lastYear]
    }

    static var dashboardComparisonCases: [ComparisonPeriod] {
        [.previousEntry, .initialValue, .lastMonth, .lastQuarter, .ytd, .lastYear]
    }

    /// Find the reference value to compare against from a list of snapshots
    func referenceBalance(for snapshot: BalanceSnapshot, in snapshots: [BalanceSnapshot]) -> Double? {
        let sorted = snapshots.sorted { $0.date < $1.date }
        guard let idx = sorted.firstIndex(where: { $0.id == snapshot.id }) else { return nil }

        switch self {
        case .previousEntry:
            guard idx > 0 else { return nil }
            return sorted[idx - 1].balance

        case .initialValue:
            guard idx > 0 else { return nil }
            return sorted.first!.balance

        case .principal:
            return nil

        case .lastMonth:
            let refDate = Calendar.current.date(byAdding: .month, value: -1, to: snapshot.date)!
            return sorted.last(where: { $0.date <= refDate })?.balance

        case .lastQuarter:
            let refDate = Calendar.current.date(byAdding: .month, value: -3, to: snapshot.date)!
            return sorted.last(where: { $0.date <= refDate })?.balance

        case .ytd:
            let startOfYear = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: snapshot.date))!
            return sorted.last(where: { $0.date <= startOfYear })?.balance

        case .lastYear:
            let refDate = Calendar.current.date(byAdding: .year, value: -1, to: snapshot.date)!
            return sorted.last(where: { $0.date <= refDate })?.balance
        }
    }

    /// Compute change label and positive/negative for any balance diff
    func changeLabel(current: Double, reference: Double, isLiability: Bool) -> (label: String, positive: Bool) {
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        // For liabilities, decrease = positive
        let isPositive = isLiability ? diff <= 0 : diff >= 0
        let displayDiff = isLiability ? -diff : diff
        let sign = displayDiff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(displayDiff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(pct)))%)",
            positive: isPositive
        )
    }
}
