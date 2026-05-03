import Foundation
import Combine
import UserNotifications
import OSLog

/// Reminder frequency options
enum ReminderFrequency: String, CaseIterable, Identifiable {
    case weekly = "Weekly"
    case biweekly = "Every 2 Weeks"
    case monthly = "Monthly"
    case quarterly = "Quarterly"

    var id: String { rawValue }

    /// Day interval between reminders
    var dayInterval: Int {
        switch self {
        case .weekly: return 7
        case .biweekly: return 14
        case .monthly: return 30
        case .quarterly: return 90
        }
    }

    var description: String {
        switch self {
        case .weekly: return "Every week"
        case .biweekly: return "Every 2 weeks"
        case .monthly: return "Every month"
        case .quarterly: return "Every 3 months"
        }
    }
}

/// Manages local notification reminders for updating net worth
@MainActor
final class NotificationService: ObservableObject {
    static let shared = NotificationService()

    private let reminderIdentifierPrefix = "com.networthpath.updateReminder"
    private let scheduledReminderCount = 12
    private let defaults = UserDefaults.standard
    private let logger = Logger(subsystem: "com.vishal.NetWorthTracker", category: "notifications")
    private let enabledKey = "reminderEnabled"
    private let frequencyKey = "reminderFrequency"
    private let hourKey = "reminderHour"
    private let dayOfWeekKey = "reminderDayOfWeek"
    private let dayOfMonthKey = "reminderDayOfMonth"

    @Published var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: enabledKey) }
    }

    @Published var frequency: ReminderFrequency {
        didSet { defaults.set(frequency.rawValue, forKey: frequencyKey) }
    }

    /// Hour of day (0-23) to deliver reminders
    @Published var hour: Int {
        didSet { defaults.set(hour, forKey: hourKey) }
    }

    /// Day of week for weekly/biweekly (1 = Sunday … 7 = Saturday)
    @Published var dayOfWeek: Int {
        didSet { defaults.set(dayOfWeek, forKey: dayOfWeekKey) }
    }

    /// Day of month for monthly/quarterly (1-28)
    @Published var dayOfMonth: Int {
        didSet { defaults.set(dayOfMonth, forKey: dayOfMonthKey) }
    }

    private init() {
        self.isEnabled = defaults.bool(forKey: enabledKey)
        let rawFrequency = defaults.string(forKey: frequencyKey) ?? ReminderFrequency.monthly.rawValue
        self.frequency = ReminderFrequency(rawValue: rawFrequency) ?? .monthly
        let savedHour = defaults.object(forKey: hourKey) as? Int
        self.hour = savedHour ?? 9 // default 9 AM
        let savedDayOfWeek = defaults.object(forKey: dayOfWeekKey) as? Int
        self.dayOfWeek = savedDayOfWeek ?? 1 // default Sunday
        let savedDayOfMonth = defaults.object(forKey: dayOfMonthKey) as? Int
        self.dayOfMonth = savedDayOfMonth ?? 1 // default 1st
    }

    /// Request notification permission from the system
    func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            return granted
        } catch {
            logger.error("Notification permission request failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Check current authorization status
    func authorizationStatus() async -> UNAuthorizationStatus {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        return settings.authorizationStatus
    }

    /// Compute next trigger date based on frequency and selected day
    private func computeNextTriggerDate(from startDate: Date = Date()) -> Date? {
        let calendar = Calendar.current
        let now = startDate

        switch frequency {
        case .weekly:
            return nextDateFor(weekday: dayOfWeek, hour: hour, weeksAhead: 1, from: now, calendar: calendar)
        case .biweekly:
            return nextDateFor(weekday: dayOfWeek, hour: hour, weeksAhead: 2, from: now, calendar: calendar)
        case .monthly:
            return nextDateFor(day: dayOfMonth, hour: hour, monthsAhead: 1, from: now, calendar: calendar)
        case .quarterly:
            return nextDateFor(day: dayOfMonth, hour: hour, monthsAhead: 3, from: now, calendar: calendar)
        }
    }

    private func computeUpcomingTriggerDates(limit: Int) -> [Date] {
        guard limit > 0, var nextDate = computeNextTriggerDate() else {
            return []
        }

        var dates: [Date] = [nextDate]
        let calendar = Calendar.current

        while dates.count < limit {
            let followingDate: Date?
            switch frequency {
            case .weekly:
                followingDate = calendar.date(byAdding: .weekOfYear, value: 1, to: nextDate)
            case .biweekly:
                followingDate = calendar.date(byAdding: .weekOfYear, value: 2, to: nextDate)
            case .monthly:
                followingDate = calendar.date(byAdding: .month, value: 1, to: nextDate)
            case .quarterly:
                followingDate = calendar.date(byAdding: .month, value: 3, to: nextDate)
            }

            guard let followingDate else { break }
            nextDate = followingDate
            dates.append(followingDate)
        }

        return dates
    }

    private func nextDateFor(weekday: Int, hour: Int, weeksAhead: Int, from now: Date, calendar: Calendar) -> Date? {
        var components = DateComponents()
        components.weekday = weekday
        components.hour = hour
        components.minute = 0

        // Next matching weekday at or after now (at the given hour)
        guard var next = calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime) else {
            return nil
        }

        // For biweekly, add an extra week if needed to get the right cadence
        if weeksAhead > 1 {
            next = calendar.date(byAdding: .weekOfYear, value: weeksAhead - 1, to: next) ?? next
        }
        return next
    }

    private func nextDateFor(day: Int, hour: Int, monthsAhead: Int, from now: Date, calendar: Calendar) -> Date? {
        // Compute the target date: the given day of this/next/future month
        var components = calendar.dateComponents([.year, .month], from: now)
        components.day = day
        components.hour = hour
        components.minute = 0

        guard var candidate = calendar.date(from: components) else { return nil }

        // If the candidate is in the past, advance by monthsAhead
        if candidate <= now {
            candidate = calendar.date(byAdding: .month, value: monthsAhead, to: candidate) ?? candidate
        }
        return candidate
    }

    /// Schedule or re-schedule the recurring reminder based on current settings
    func scheduleReminder() async {
        let center = UNUserNotificationCenter.current()

        // Cancel any existing reminders first
        center.removePendingNotificationRequests(withIdentifiers: reminderIdentifiers)

        guard isEnabled else { return }

        // Check permission
        let status = await authorizationStatus()
        if status == .notDetermined {
            let granted = await requestPermission()
            if !granted { return }
        } else if status == .denied {
            return
        }

        // Create content
        let content = UNMutableNotificationContent()
        content.title = "Time to update your net worth"
        content.body = "Keep your NetWorthPath data fresh by logging your latest balances."
        content.sound = .default

        let triggerDates = computeUpcomingTriggerDates(limit: scheduledReminderCount)
        guard !triggerDates.isEmpty else { return }

        let calendar = Calendar.current

        do {
            for (index, triggerDate) in triggerDates.enumerated() {
                let triggerComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: triggerDate)
                let trigger = UNCalendarNotificationTrigger(
                    dateMatching: triggerComponents,
                    repeats: false
                )
                let request = UNNotificationRequest(
                    identifier: reminderIdentifier(for: index),
                    content: content,
                    trigger: trigger
                )
                try await center.add(request)
            }
        } catch {
            logger.error("Failed to schedule reminder notifications: \(error.localizedDescription)")
        }
    }

    /// Cancel all scheduled reminders
    func cancelAll() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: reminderIdentifiers)
    }

    /// Get the next scheduled reminder date, if any
    func nextReminderDate() async -> Date? {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        return requests
            .filter { reminderIdentifiers.contains($0.identifier) }
            .compactMap { request in
                (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            }
            .sorted()
            .first
    }

    private var reminderIdentifiers: [String] {
        (0..<scheduledReminderCount).map(reminderIdentifier(for:))
    }

    private func reminderIdentifier(for index: Int) -> String {
        "\(reminderIdentifierPrefix).\(index)"
    }
}

/// Helper for weekday names
extension NotificationService {
    static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    static func weekdayName(_ weekday: Int) -> String {
        guard weekday >= 1 && weekday <= 7 else { return "Sunday" }
        return weekdayNames[weekday - 1]
    }

    static func ordinalDay(_ day: Int) -> String {
        let suffix: String
        switch day {
        case 1, 21, 31: suffix = "st"
        case 2, 22: suffix = "nd"
        case 3, 23: suffix = "rd"
        default: suffix = "th"
        }
        return "\(day)\(suffix)"
    }
}
