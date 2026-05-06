import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var runtimeState: AppRuntimeState
    @StateObject private var appSettings = AppSettings()
    @StateObject private var storeManager = StoreManager.shared

    var body: some View {
        Group {
            if appSettings.isFaceIDEnabled && !appSettings.isUnlocked {
                LockScreenView()
                    .environmentObject(appSettings)
                    .environmentObject(storeManager)
            } else {
                VStack(spacing: 0) {
                    if runtimeState.isUsingInMemoryStore {
                        StorageModeBanner()
                    }

                    TabView {
                        DashboardView()
                            .tabItem {
                                Label("Net Worth", systemImage: "chart.pie.fill")
                            }

                        Group {
                            if storeManager.isPremium {
                                InsightsView()
                            } else {
                                PremiumGateView(feature: "Breakdown")
                            }
                        }
                        .tabItem {
                            Label("Breakdown", systemImage: "chart.bar.fill")
                        }

                        EquityTrendView()
                            .tabItem {
                                Label("Equity", systemImage: "house.fill")
                            }

                        IncomeView()
                        .tabItem {
                            Label("Income", systemImage: "dollarsign.circle.fill")
                        }

                        Group {
                            if storeManager.isPremium {
                                ProjectionsView()
                            } else {
                                PremiumGateView(feature: "Projections")
                            }
                        }
                        .tabItem {
                            Label("Insights", systemImage: "lightbulb.fill")
                        }
                    }
                }
                .tint(.indigo)
                .environmentObject(appSettings)
                .environmentObject(storeManager)
            }
        }
        .alert("Limited Storage Mode", isPresented: $runtimeState.showStorageWarning) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("The app could not open your saved database and is running with temporary in-memory storage. New changes may not persist after the app closes.")
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                appSettings.relockIfNeeded()
            }
        }
    }
}

private struct StorageModeBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Limited Storage Mode")
                    .font(.subheadline.weight(.semibold))
                Text("This session is using temporary storage. Changes may not be saved after the app closes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
    }
}
