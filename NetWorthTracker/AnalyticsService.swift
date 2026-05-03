import Foundation

#if canImport(FirebaseAnalytics)
import FirebaseAnalytics
#endif

enum AppTab: String {
    case dashboard
    case insights
    case equity
    case income
}

enum SubscriptionTier: String {
    case free
    case monthly
    case annual
    case lifetime
}

@MainActor
final class AnalyticsService {
    static let shared = AnalyticsService()

    private let launchDate = Date()
    private var hasLoggedDashboardLoad = false

    private init() {}

    func logAppOpened() {
        logEvent("app_opened")
    }

    func logTabOpened(_ tab: AppTab) {
        logEvent("tab_opened", parameters: [
            "tab_name": tab.rawValue
        ])
    }

    func logDashboardLoadedIfNeeded() {
        guard !hasLoggedDashboardLoad else { return }
        hasLoggedDashboardLoad = true

        let loadTimeMs = Int(Date().timeIntervalSince(launchDate) * 1000)
        logEvent("dashboard_loaded", parameters: [
            "load_time_ms": loadTimeMs
        ])
    }

    func syncSubscriptionTier(_ tier: SubscriptionTier) {
        #if canImport(FirebaseAnalytics)
        Analytics.setUserProperty(tier.rawValue, forName: "subscription_tier")
        #else
        _ = tier
        #endif
    }

    func logSubscriptionStarted(_ tier: SubscriptionTier) {
        guard tier != .free else { return }
        logEvent("subscription_started", parameters: [
            "plan_type": tier.rawValue
        ])
    }

    private func logEvent(_ name: String, parameters: [String: Any]? = nil) {
        #if canImport(FirebaseAnalytics)
        Analytics.logEvent(name, parameters: parameters)
        #else
        _ = (name, parameters)
        #endif
    }
}
