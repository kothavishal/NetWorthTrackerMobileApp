import Foundation
import Combine
import FirebaseRemoteConfig

/// Manages time-limited offer availability (e.g. lifetime premium)
///
/// Uses Firebase Remote Config as primary source with a client-side fallback
/// so the app works even if Remote Config fails to load.
@MainActor
final class OfferConfig: ObservableObject {
    static let shared = OfferConfig()

    @Published private(set) var lifetimeOfferEnabled: Bool = true
    @Published private(set) var lifetimeOfferEndDate: Date?

    // Fallback cutoff (client-side) — used if Remote Config is unavailable.
    // Update this before shipping each new version if you want to extend the offer.
    private static let fallbackEndDate: Date? = {
        var components = DateComponents()
        components.year = 2026
        components.month = 8
        components.day = 2
        return Calendar.current.date(from: components)
    }()

    private let remoteConfig: RemoteConfig

    private init() {
        self.remoteConfig = RemoteConfig.remoteConfig()

        // Defaults: served if Remote Config has never successfully fetched
        let defaults: [String: NSObject] = [
            "lifetime_offer_enabled": true as NSObject,
            "lifetime_offer_end_date_iso": "" as NSObject
        ]
        remoteConfig.setDefaults(defaults)

        // Min fetch interval: 1 hour in production, 0 in dev for easier testing
        let settings = RemoteConfigSettings()
        #if DEBUG
        settings.minimumFetchInterval = 0
        #else
        settings.minimumFetchInterval = 3600
        #endif
        remoteConfig.configSettings = settings

        // Initial evaluation with defaults
        evaluateAvailability()
    }

    /// Fetch remote config and re-evaluate offer availability
    func fetchAndActivate() async {
        do {
            let status = try await remoteConfig.fetchAndActivate()
            print("RemoteConfig fetch status: \(status)")
            evaluateAvailability()
        } catch {
            print("RemoteConfig fetch failed: \(error). Using fallback.")
            evaluateAvailability()
        }
    }

    /// Re-evaluate whether the lifetime offer is currently available
    private func evaluateAvailability() {
        let remoteEnabled = remoteConfig.configValue(forKey: "lifetime_offer_enabled").boolValue
        let remoteEndDateString = remoteConfig.configValue(forKey: "lifetime_offer_end_date_iso").stringValue ?? ""

        // Parse remote end date if provided
        let remoteEndDate: Date?
        if remoteEndDateString.isEmpty {
            remoteEndDate = nil
        } else {
            let formatter = ISO8601DateFormatter()
            remoteEndDate = formatter.date(from: remoteEndDateString)
        }

        // Determine effective end date: remote takes precedence, fall back to hardcoded
        let effectiveEndDate = remoteEndDate ?? Self.fallbackEndDate
        self.lifetimeOfferEndDate = effectiveEndDate

        // Offer is available if: remote flag is on AND current date is before end date
        let now = Date()
        let notExpired = effectiveEndDate == nil || now < effectiveEndDate!
        self.lifetimeOfferEnabled = remoteEnabled && notExpired
    }

    /// Human-readable countdown string for UI (e.g. "Ends in 12 days")
    var countdownString: String? {
        guard let end = lifetimeOfferEndDate, lifetimeOfferEnabled else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: end).day ?? 0
        if days <= 0 {
            return "Last day"
        } else if days == 1 {
            return "Ends tomorrow"
        } else if days <= 30 {
            return "Ends in \(days) days"
        } else {
            let months = days / 30
            return "Ends in \(months) month\(months > 1 ? "s" : "")"
        }
    }
}
