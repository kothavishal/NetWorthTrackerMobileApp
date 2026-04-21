import SwiftUI
import SwiftData

@main
struct NetWorthTrackerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .modelContainer(for: [Account.self, BalanceSnapshot.self])
    }
}
