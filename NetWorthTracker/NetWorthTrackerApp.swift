import SwiftUI
import SwiftData
import FirebaseCore
import OSLog



@main
struct NetWorthTrackerApp: App {
    private static let logger = Logger(subsystem: "com.vishal.NetWorthTracker", category: "storage")
    private let runtimeState: AppRuntimeState
    private let sharedModelContainer: ModelContainer

    init() {
        FirebaseApp.configure()
        AnalyticsService.shared.logAppOpened()
        let runtimeState = AppRuntimeState()
        self.runtimeState = runtimeState
        self.sharedModelContainer = Self.makeSharedModelContainer(runtimeState: runtimeState)
    }

    private static func makeSharedModelContainer(runtimeState: AppRuntimeState) -> ModelContainer {
        let schema = Schema([Account.self, BalanceSnapshot.self, W2Record.self, TaxReturn.self, OtherIncome.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            Self.logger.error("Persistent ModelContainer creation failed. Falling back to in-memory storage: \(error.localizedDescription)")
            runtimeState.markUsingInMemoryStore()
            do {
                let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                return try ModelContainer(for: schema, configurations: [memoryConfig])
            } catch {
                fatalError("Could not create ModelContainer or safe in-memory fallback: \(error)")
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environmentObject(runtimeState)
                .task {
                    // Re-schedule reminder on every launch so the next one fires at the right interval
                    await NotificationService.shared.scheduleReminder()
                    // Fetch remote config for time-limited offers
                    await OfferConfig.shared.fetchAndActivate()
                }
        }
        .modelContainer(sharedModelContainer)
    }
}
