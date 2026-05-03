import SwiftUI
import StoreKit

struct PaywallView: View {
    @EnvironmentObject var storeManager: StoreManager
    @ObservedObject private var offerConfig = OfferConfig.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showingRestoreAlert = false
    @State private var restoreAlertTitle = ""
    @State private var restoreAlertMessage = ""
    @State private var restoreSucceeded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    VStack(spacing: 12) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.yellow)

                        Text("Unlock Premium")
                            .font(.title.weight(.bold))

                        Text("Get the full picture of your finances")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 20)

                    // Features
                    VStack(alignment: .leading, spacing: 12) {
                        featureRow(icon: "chart.bar.fill", title: "Insights", desc: "Category & owner breakdowns with pie charts and trends")
                        featureRow(icon: "house.fill", title: "Equity Tracking", desc: "Link assets to loans and track equity growth")
                        featureRow(icon: "dollarsign.circle.fill", title: "Income & Taxes", desc: "W-2 tracking, tax returns, spending estimates")
                        featureRow(icon: "line.3.horizontal.decrease.circle.fill", title: "Advanced Filters", desc: "Filter by owner, category, custom date comparisons")
                        featureRow(icon: "chart.line.uptrend.xyaxis", title: "Benchmark Comparison", desc: "Compare your growth vs S&P 500 and other indices")
                        featureRow(icon: "square.and.arrow.up", title: "Export & Import", desc: "CSV export/import for all your data")
                    }
                    .padding(.horizontal)

                    // Products
                    if storeManager.isLoading {
                        ProgressView("Loading plans...")
                            .padding()
                    } else if storeManager.products.isEmpty {
                        VStack(spacing: 12) {
                            Text("Plans unavailable")
                                .font(.subheadline.weight(.semibold))
                            Text("Make sure StoreKit configuration is set in your scheme, or check your internet connection.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button {
                                Task { await storeManager.loadProducts() }
                            } label: {
                                Text("Retry")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.indigo)
                            }
                        }
                        .padding()
                    } else {
                        VStack(spacing: 12) {
                            ForEach(visibleProducts, id: \.id) { product in
                                Button {
                                    Task { await storeManager.purchase(product) }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(product.displayName)
                                                    .font(.subheadline.weight(.semibold))
                                                if isLifetime(product), let countdown = offerConfig.countdownString {
                                                    Text(countdown)
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(.white)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Color.orange)
                                                        .clipShape(Capsule())
                                                }
                                            }
                                            Text(product.description)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(product.displayPrice)
                                            .font(.subheadline.weight(.bold))
                                    }
                                    .padding()
                                    .background(Color.indigo.opacity(0.1))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }

                    if let error = storeManager.purchaseError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal)
                    }

                    // Restore
                    Button {
                        Task {
                            await storeManager.restore()
                            if storeManager.isPremium {
                                restoreAlertTitle = "Purchases Restored"
                                restoreAlertMessage = "Premium features are now unlocked."
                                restoreSucceeded = true
                            } else if let error = storeManager.purchaseError {
                                restoreAlertTitle = "Restore Failed"
                                restoreAlertMessage = error
                                restoreSucceeded = false
                                storeManager.purchaseError = nil
                            } else {
                                restoreAlertTitle = "No Purchases Found"
                                restoreAlertMessage = "We couldn't find any previous purchases for this Apple ID."
                                restoreSucceeded = false
                            }
                            showingRestoreAlert = true
                        }
                    } label: {
                        Text("Restore Purchases")
                            .font(.caption)
                            .foregroundStyle(.indigo)
                    }

                    Spacer(minLength: 20)
                }
            }
            .navigationTitle("Premium")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .alert(restoreAlertTitle, isPresented: $showingRestoreAlert) {
                Button("OK") {
                    if restoreSucceeded {
                        dismiss()
                    }
                }
            } message: {
                Text(restoreAlertMessage)
            }
        }
    }

    private func isLifetime(_ product: Product) -> Bool {
        product.id == StoreManager.premiumLifetimeID
    }

    private var visibleProducts: [Product] {
        if offerConfig.lifetimeOfferEnabled {
            return storeManager.products
        }
        // Lifetime offer expired — hide it
        return storeManager.products.filter { !isLifetime($0) }
    }

    private func featureRow(icon: String, title: String, desc: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.indigo)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(desc)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Premium Gate Overlay

struct PremiumGateView: View {
    @EnvironmentObject var storeManager: StoreManager
    @State private var showingPaywall = false
    let feature: String

    var body: some View {
        ZStack {
            // Background preview with dummy charts
            ScrollView {
                VStack(spacing: 16) {
                    if feature == "Breakdown" {
                        dummyBreakdownPreview
                    } else {
                        dummyInsightsPreview
                    }
                }
                .padding(.top, 60)
            }
            .blur(radius: 6)
            .allowsHitTesting(false)

            // Overlay
            VStack(spacing: 16) {
                Spacer()

                VStack(spacing: 12) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.yellow)

                    Text("Unlock \(feature)")
                        .font(.title3.weight(.bold))

                    Text("Get detailed breakdowns, trends, projections, and more")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    Button {
                        showingPaywall = true
                    } label: {
                        Label("Unlock Premium", systemImage: "crown.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .background(Color.indigo)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }

                    Button {
                        Task { await storeManager.restore() }
                    } label: {
                        Text("Restore Purchases")
                            .font(.caption)
                            .foregroundStyle(.indigo)
                    }
                }
                .padding(24)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .shadow(color: .black.opacity(0.1), radius: 20, y: 10)
                .padding(.horizontal, 24)

                Spacer()
            }
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallView()
        }
    }

    // MARK: - Dummy Previews

    private var dummyBreakdownPreview: some View {
        VStack(spacing: 16) {
            // Fake segmented picker
            HStack {
                ForEach(["Assets", "Liabilities", "Equity"], id: \.self) { tab in
                    Text(tab)
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(tab == "Assets" ? Color.indigo.opacity(0.2) : Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal)

            // Fake pie chart
            ZStack {
                Circle()
                    .trim(from: 0, to: 0.45)
                    .stroke(Color.green.opacity(0.6), lineWidth: 30)
                    .frame(width: 120, height: 120)
                Circle()
                    .trim(from: 0.45, to: 0.75)
                    .stroke(Color.blue.opacity(0.6), lineWidth: 30)
                    .frame(width: 120, height: 120)
                Circle()
                    .trim(from: 0.75, to: 1.0)
                    .stroke(Color.orange.opacity(0.6), lineWidth: 30)
                    .frame(width: 120, height: 120)

                VStack(spacing: 2) {
                    Text("$850K")
                        .font(.headline.weight(.bold))
                    Text("Total")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 20)

            // Fake legend
            HStack(spacing: 20) {
                legendDot(color: .green, label: "Stocks 45%")
                legendDot(color: .blue, label: "401k 30%")
                legendDot(color: .orange, label: "Cash 25%")
            }

            // Fake trend lines
            dummyTrendChart
                .padding(.horizontal)

            // Fake account rows
            ForEach(0..<4) { i in
                HStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.gray.opacity(0.15))
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.gray.opacity(0.2))
                            .frame(width: CGFloat.random(in: 80...140), height: 12)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.gray.opacity(0.12))
                            .frame(width: 60, height: 10)
                    }
                    Spacer()
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.gray.opacity(0.2))
                        .frame(width: 70, height: 14)
                }
                .padding(.horizontal)
            }
        }
    }

    private var dummyInsightsPreview: some View {
        VStack(spacing: 20) {
            // Projection section
            VStack(spacing: 8) {
                HStack {
                    Text("Net Worth Projection")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("24 months")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(Capsule())
                }
                .padding(.horizontal)

                // Fan chart with 3 projection lines
                GeometryReader { geo in
                    let w = geo.size.width
                    let h: CGFloat = 160
                    // Optimistic
                    Path { path in
                        let pts: [CGFloat] = [0.35, 0.38, 0.42, 0.47, 0.53, 0.60, 0.68, 0.77, 0.85, 0.92]
                        for (i, p) in pts.enumerated() {
                            let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                            let y = h * (1 - p)
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(Color.green.opacity(0.4), lineWidth: 1.5)

                    // Average
                    Path { path in
                        let pts: [CGFloat] = [0.35, 0.37, 0.40, 0.43, 0.47, 0.51, 0.55, 0.60, 0.65, 0.70]
                        for (i, p) in pts.enumerated() {
                            let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                            let y = h * (1 - p)
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(Color.indigo.opacity(0.6), lineWidth: 2)

                    // Conservative
                    Path { path in
                        let pts: [CGFloat] = [0.35, 0.36, 0.37, 0.39, 0.41, 0.43, 0.45, 0.47, 0.49, 0.52]
                        for (i, p) in pts.enumerated() {
                            let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                            let y = h * (1 - p)
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(Color.orange.opacity(0.4), lineWidth: 1.5)

                    // Fill between optimistic and conservative
                    Path { path in
                        let optPts: [CGFloat] = [0.35, 0.38, 0.42, 0.47, 0.53, 0.60, 0.68, 0.77, 0.85, 0.92]
                        let conPts: [CGFloat] = [0.35, 0.36, 0.37, 0.39, 0.41, 0.43, 0.45, 0.47, 0.49, 0.52]
                        for (i, p) in optPts.enumerated() {
                            let x = w * CGFloat(i) / CGFloat(optPts.count - 1)
                            let y = h * (1 - p)
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        for i in stride(from: conPts.count - 1, through: 0, by: -1) {
                            let x = w * CGFloat(i) / CGFloat(conPts.count - 1)
                            let y = h * (1 - conPts[i])
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        path.closeSubpath()
                    }
                    .fill(Color.indigo.opacity(0.06))
                }
                .frame(height: 160)
                .padding(.horizontal)

                // Legend
                HStack(spacing: 16) {
                    legendDot(color: .green, label: "Optimistic")
                    legendDot(color: .indigo, label: "Average")
                    legendDot(color: .orange, label: "Conservative")
                }
            }

            // Milestone section
            VStack(alignment: .leading, spacing: 10) {
                Text("Milestone Calculator")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal)

                // Quick target pills
                HStack(spacing: 8) {
                    ForEach(["$500K", "$1M", "$2M", "$5M"], id: \.self) { target in
                        Text(target)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(target == "$1M" ? Color.indigo.opacity(0.2) : Color(.secondarySystemBackground))
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal)

                // Milestone results
                VStack(spacing: 6) {
                    milestoneRow(label: "Optimistic", time: "2y 4m", color: .green)
                    milestoneRow(label: "Average", time: "3y 8m", color: .indigo)
                    milestoneRow(label: "Conservative", time: "5y 2m", color: .orange)
                }
                .padding(.horizontal)
            }

            // Smart insights
            VStack(alignment: .leading, spacing: 10) {
                Text("Smart Insights")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal)

                insightCard(icon: "arrow.up.right.circle.fill", title: "Strong Growth", detail: "Net worth grew 12% in the last quarter", color: .green)
                insightCard(icon: "flag.fill", title: "Next Milestone: $1M", detail: "At current pace, you'll reach this in ~3y 8m", color: .indigo)
                insightCard(icon: "star.fill", title: "Great Savings Rate", detail: "You saved 35% of gross income last year", color: .yellow)
                insightCard(icon: "exclamationmark.triangle.fill", title: "Growth Slowing", detail: "Last 2 months below your 6-month average", color: .orange)
            }

            Spacer(minLength: 40)
        }
        .padding(.top, 8)
    }

    private func milestoneRow(label: String, time: String, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption.weight(.semibold))
            Spacer()
            Text(time).font(.caption.weight(.semibold)).foregroundStyle(color)
        }
    }

    private func insightCard(icon: String, title: String, detail: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }

    private var dummyTrendChart: some View {
        // Simple fake line chart
        GeometryReader { geo in
            let w = geo.size.width
            let h: CGFloat = 140
            let points: [CGFloat] = [0.3, 0.25, 0.4, 0.35, 0.5, 0.45, 0.6, 0.55, 0.7, 0.75]
            Path { path in
                for (i, p) in points.enumerated() {
                    let x = w * CGFloat(i) / CGFloat(points.count - 1)
                    let y = h * (1 - p)
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(Color.green.opacity(0.5), lineWidth: 2)

            Path { path in
                let points2: [CGFloat] = [0.2, 0.22, 0.3, 0.28, 0.35, 0.4, 0.38, 0.45, 0.5, 0.55]
                for (i, p) in points2.enumerated() {
                    let x = w * CGFloat(i) / CGFloat(points2.count - 1)
                    let y = h * (1 - p)
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(Color.blue.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
        .frame(height: 140)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Premium Blur Overlay (for inline sections)

struct PremiumBlurOverlay: View {
    @EnvironmentObject var storeManager: StoreManager
    @State private var showingPaywall = false
    var label: String = "Unlock with Premium"

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.title3)
                .foregroundStyle(.indigo)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.indigo)
            Button {
                showingPaywall = true
            } label: {
                Text("Upgrade")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color.indigo)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $showingPaywall) {
            PaywallView()
        }
    }
}
