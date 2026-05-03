import Foundation

enum ChartTimePeriod: String, CaseIterable {
    case all = "All"
    case prev = "Prev"
    case ytd = "YTD"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case oneYear = "1Y"

    var shortLabel: String { rawValue }

    /// Returns the start date for this period, or nil for "All" / "Prev"
    /// (Prev uses previous snapshot as reference, not a date cutoff)
    var startDate: Date? {
        let cal = Calendar.current
        let now = Date()
        switch self {
        case .all, .prev:
            return nil
        case .ytd:
            return cal.date(from: cal.dateComponents([.year], from: now))
        case .threeMonths:
            return cal.date(byAdding: .month, value: -3, to: now)
        case .sixMonths:
            return cal.date(byAdding: .month, value: -6, to: now)
        case .oneYear:
            return cal.date(byAdding: .year, value: -1, to: now)
        }
    }

    /// Filter a net worth history array to this period
    func filter(_ history: [(date: Date, netWorth: Double)]) -> [(date: Date, netWorth: Double)] {
        if self == .prev {
            return Array(history.suffix(2))
        }
        guard let start = startDate else { return history }
        return history.filter { $0.date >= start }
    }

    /// Filter a balance history array to this period
    func filterBalance(_ history: [(date: Date, balance: Double)]) -> [(date: Date, balance: Double)] {
        if self == .prev {
            return Array(history.suffix(2))
        }
        guard let start = startDate else { return history }
        return history.filter { $0.date >= start }
    }

    /// Filter snapshots to this period
    func filterSnapshots(_ snapshots: [BalanceSnapshot]) -> [BalanceSnapshot] {
        if self == .prev {
            return Array(snapshots.suffix(2))
        }
        guard let start = startDate else { return snapshots }
        return snapshots.filter { $0.date >= start }
    }
}
