import Foundation

func nearestDate(to target: Date, in dates: [Date]) -> Date? {
    dates.min { lhs, rhs in
        abs(lhs.timeIntervalSince(target)) < abs(rhs.timeIntervalSince(target))
    }
}
