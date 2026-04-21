import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem {
                    Label("Dashboard", systemImage: "chart.pie.fill")
                }

            InsightsView()
                .tabItem {
                    Label("Categories", systemImage: "chart.bar.fill")
                }

            EquityTrendView()
                .tabItem {
                    Label("Equity", systemImage: "house.fill")
                }
        }
        .tint(.indigo)
    }
}
