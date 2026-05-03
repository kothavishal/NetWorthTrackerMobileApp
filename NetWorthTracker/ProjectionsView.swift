import SwiftUI
import SwiftData
import Charts

struct ProjectionsView: View {
    @Query private var accounts: [Account]
    @Query(sort: \W2Record.year) private var w2Records: [W2Record]
    @Query(sort: \TaxReturn.year) private var taxReturns: [TaxReturn]

    @State private var projectionMonths: Double = 24
    @State private var milestoneTarget: String = ""
    @State private var cachedHistory: [(date: Date, netWorth: Double)] = []
    @State private var cachedGrowth: [Double] = []
    @State private var isLoaded = false
    @State private var trendWindow: TrendWindow = .sixMonths

    enum TrendWindow: String, CaseIterable {
        case threeMonths = "3M"
        case sixMonths = "6M"
        case oneYear = "1Y"
        case twoYears = "2Y"
        case all = "All"

        var months: Int? {
            switch self {
            case .threeMonths: return 3
            case .sixMonths: return 6
            case .oneYear: return 12
            case .twoYears: return 24
            case .all: return nil
            }
        }

        var label: String {
            switch self {
            case .threeMonths: return "3 months"
            case .sixMonths: return "6 months"
            case .oneYear: return "1 year"
            case .twoYears: return "2 years"
            case .all: return "all time"
            }
        }
    }

    // MARK: - Cached Values

    private var currentNetWorth: Double { cachedHistory.last?.netWorth ?? 0 }

    private var avgMonthlyGrowth: Double {
        cachedGrowth.isEmpty ? 0 : cachedGrowth.reduce(0, +) / Double(cachedGrowth.count)
    }

    private var optimisticGrowth: Double { cachedGrowth.max() ?? 0 }
    private var conservativeGrowth: Double { cachedGrowth.min() ?? 0 }

    // MARK: - Projections

    private func projectNetWorth(months: Int, monthlyGrowth: Double) -> [(month: Int, value: Double)] {
        (0...months).map { m in
            (month: m, value: currentNetWorth + monthlyGrowth * Double(m))
        }
    }

    // MARK: - Milestone

    /// Dynamic quick-target milestones based on current net worth
    private var quickTargets: [Int] {
        let nw = currentNetWorth
        guard nw > 0 else {
            return [100_000, 250_000, 500_000, 1_000_000, 2_000_000]
        }

        // Round down to nearest "nice" number at the same order of magnitude
        let magnitude = pow(10, floor(log10(max(nw, 1))))
        let rounded = floor(nw / magnitude) * magnitude

        // Generate targets at meaningful increments above current net worth
        let multipliers: [Double] = [1.5, 2.0, 3.0, 4.0, 5.0]
        var targets: [Int] = []
        for m in multipliers {
            let raw = rounded * m
            // Round to a clean number
            let clean: Int
            if raw >= 10_000_000 {
                clean = Int((raw / 5_000_000).rounded()) * 5_000_000
            } else if raw >= 1_000_000 {
                clean = Int((raw / 1_000_000).rounded()) * 1_000_000
            } else if raw >= 100_000 {
                clean = Int((raw / 100_000).rounded()) * 100_000
            } else if raw >= 10_000 {
                clean = Int((raw / 10_000).rounded()) * 10_000
            } else {
                clean = Int((raw / 1_000).rounded()) * 1_000
            }
            if Double(clean) > nw && !targets.contains(clean) {
                targets.append(clean)
            }
        }

        // Ensure we have at least 3 targets
        if targets.count < 3 {
            let fallbacks = [100_000, 250_000, 500_000, 1_000_000, 2_000_000, 5_000_000, 10_000_000, 20_000_000, 50_000_000]
            for f in fallbacks {
                if Double(f) > nw && !targets.contains(f) {
                    targets.append(f)
                }
                if targets.count >= 5 { break }
            }
        }

        return Array(targets.sorted().prefix(5))
    }

    private var milestoneMonths: (conservative: Int?, average: Int?, optimistic: Int?)? {
        guard let target = Double(milestoneTarget), target > currentNetWorth else { return nil }
        let gap = target - currentNetWorth

        let avg = avgMonthlyGrowth > 0 ? Int(ceil(gap / avgMonthlyGrowth)) : nil
        let opt = optimisticGrowth > 0 ? Int(ceil(gap / optimisticGrowth)) : nil
        let con = conservativeGrowth > 0 ? Int(ceil(gap / conservativeGrowth)) : nil

        return (conservative: con, average: avg, optimistic: opt)
    }

    // MARK: - Rule-Based Insights

    private var insights: [(icon: String, title: String, detail: String, color: Color)] {
        var results: [(icon: String, title: String, detail: String, color: Color)] = []
        let g = cachedGrowth

        // Growth slowed
        if g.count >= 4 {
            let recentAvg = g.suffix(2).reduce(0, +) / 2.0
            let olderAvg = g.prefix(g.count - 2).reduce(0, +) / Double(max(1, g.count - 2))
            if olderAvg > 0 && recentAvg < olderAvg * 0.7 {
                results.append((
                    icon: "arrow.down.right",
                    title: "Growth Slowing",
                    detail: "Recent monthly growth (\(recentAvg.abbreviated)) is below your earlier average (\(olderAvg.abbreviated)).",
                    color: .orange
                ))
            } else if recentAvg > olderAvg * 1.3 {
                results.append((
                    icon: "arrow.up.right",
                    title: "Growth Accelerating",
                    detail: "Recent monthly growth (\(recentAvg.abbreviated)) is above your earlier average (\(olderAvg.abbreviated)).",
                    color: .green
                ))
            }
        }

        // Savings rate from income
        let currentYear = Calendar.current.component(.year, from: Date())
        let lastYearReturn = taxReturns.first(where: { $0.year == currentYear - 1 })
        if let tr = lastYearReturn, tr.grossIncome > 0 {
            let nwStart = cachedHistory.first(where: {
                Calendar.current.component(.year, from: $0.date) == currentYear - 1
            })?.netWorth ?? 0
            let nwEnd = cachedHistory.last(where: {
                Calendar.current.component(.year, from: $0.date) == currentYear - 1
            })?.netWorth ?? currentNetWorth
            let nwChange = nwEnd - nwStart
            let savingsRate = nwChange / tr.grossIncome * 100

            if savingsRate < 10 {
                results.append((
                    icon: "exclamationmark.triangle",
                    title: "Low Savings Rate",
                    detail: "Last year you saved \(String(format: "%.0f", savingsRate))% of gross income. Consider increasing savings.",
                    color: .red
                ))
            } else if savingsRate > 30 {
                results.append((
                    icon: "star.fill",
                    title: "Strong Savings Rate",
                    detail: "Last year you saved \(String(format: "%.0f", savingsRate))% of gross income. Great job!",
                    color: .green
                ))
            }
        }

        // Net worth milestone
        if currentNetWorth > 0 {
            let milestones = [100_000, 250_000, 500_000, 1_000_000, 2_000_000, 5_000_000]
            if let nextMilestone = milestones.first(where: { Double($0) > currentNetWorth }) {
                let gap = Double(nextMilestone) - currentNetWorth
                if avgMonthlyGrowth > 0 {
                    let months = Int(ceil(gap / avgMonthlyGrowth))
                    let years = months / 12
                    let remainingMonths = months % 12
                    let timeStr = years > 0 ? "\(years)y \(remainingMonths)m" : "\(remainingMonths)m"
                    results.append((
                        icon: "flag.fill",
                        title: "Next Milestone: \(Double(nextMilestone).abbreviated)",
                        detail: "At current pace, you'll reach this in ~\(timeStr).",
                        color: .indigo
                    ))
                }
            }
        }

        // Liability warning
        let totalLiabilities = accounts.filter { !$0.category.isAsset }.reduce(0.0) { $0 + $1.balance }
        let totalAssets = accounts.filter { $0.category.isAsset }.reduce(0.0) { $0 + $1.balance }
        if totalAssets > 0 && totalLiabilities / totalAssets > 0.5 {
            results.append((
                icon: "exclamationmark.circle",
                title: "High Debt Ratio",
                detail: "Liabilities are \(String(format: "%.0f", totalLiabilities / totalAssets * 100))% of assets. Consider paying down debt.",
                color: .orange
            ))
        }

        if results.isEmpty {
            results.append((
                icon: "checkmark.circle.fill",
                title: "Looking Good",
                detail: "No concerns detected. Keep tracking your finances!",
                color: .green
            ))
        }

        return results
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                if !isLoaded {
                    Section {
                        ProgressView("Calculating...")
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                } else {
                    if cachedHistory.count >= 3 {
                        projectionSection
                    }
                    milestoneSection
                    insightsSection
                }
            }
            .navigationTitle("Insights")
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            .onAppear { loadData() }
        }
    }

    private func loadData() {
        guard !isLoaded else { return }

        // Compute net worth history
        let allDates = Set(accounts.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } }).sorted()
        let accountData = accounts.map { (account: $0, sorted: $0.sortedSnapshots, isAsset: $0.category.isAsset) }

        cachedHistory = allDates.map { date in
            let nw = accountData.reduce(0.0) { total, entry in
                var lastBalance = 0.0
                for s in entry.sorted {
                    if Calendar.current.startOfDay(for: s.date) <= date { lastBalance = s.balance }
                    else { break }
                }
                return total + (entry.isAsset ? lastBalance : -lastBalance)
            }
            return (date: date, netWorth: nw)
        }

        recomputeGrowth()
        isLoaded = true
    }

    private func recomputeGrowth() {
        let cal = Calendar.current
        let recent: [(date: Date, netWorth: Double)]
        if let windowMonths = trendWindow.months {
            let cutoff = cal.date(byAdding: .month, value: -windowMonths, to: Date())!
            recent = cachedHistory.filter { $0.date >= cutoff }
        } else {
            recent = cachedHistory
        }

        if recent.count >= 2 {
            var growths: [Double] = []
            for i in 1..<recent.count {
                let days = cal.dateComponents([.day], from: recent[i-1].date, to: recent[i].date).day ?? 1
                if days > 0 {
                    growths.append((recent[i].netWorth - recent[i-1].netWorth) / Double(max(1, days)) * 30.0)
                }
            }
            cachedGrowth = growths
        } else {
            cachedGrowth = []
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var projectionSection: some View {
        Section(header: VStack(alignment: .leading, spacing: 2) {
            Text("Net Worth Projection")
            Text("Based on last \(trendWindow.label) trend")
                .font(.caption).foregroundStyle(.secondary)
        }) {
            // Trend window picker
            HStack(spacing: 0) {
                ForEach(TrendWindow.allCases, id: \.self) { window in
                    Button {
                        trendWindow = window
                        recomputeGrowth()
                    } label: {
                        Text(window.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(trendWindow == window ? Color.indigo : Color.clear)
                            .foregroundStyle(trendWindow == window ? Color.white : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Color(.secondarySystemBackground))
            .clipShape(Capsule())
            .frame(maxWidth: .infinity, alignment: .leading)

            // Current stats
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Current").font(.caption2).foregroundStyle(.secondary)
                    Text(currentNetWorth.abbreviated).font(.caption.weight(.semibold))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Monthly Avg").font(.caption2).foregroundStyle(.secondary)
                    Text(avgMonthlyGrowth.abbreviated).font(.caption.weight(.semibold))
                        .foregroundStyle(avgMonthlyGrowth >= 0 ? .green : .red)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Projected").font(.caption2).foregroundStyle(.secondary)
                    let projected = currentNetWorth + avgMonthlyGrowth * projectionMonths
                    Text(projected.abbreviated).font(.caption.weight(.semibold)).foregroundStyle(.indigo)
                }
                Spacer()
            }

            // Slider
            VStack(spacing: 4) {
                HStack {
                    Text("Projection: \(Int(projectionMonths)) months")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                Slider(value: $projectionMonths, in: 6...60, step: 6)
                    .tint(.indigo)
            }

            // Chart
            projectionChart
        }
    }

    @ViewBuilder
    private var projectionChart: some View {
        let months = Int(projectionMonths)
        let avgData = projectNetWorth(months: months, monthlyGrowth: avgMonthlyGrowth)
        let optData = projectNetWorth(months: months, monthlyGrowth: optimisticGrowth)
        let conData = projectNetWorth(months: months, monthlyGrowth: conservativeGrowth)

        // Legend
        HStack(spacing: 12) {
            HStack(spacing: 4) { Circle().fill(.green).frame(width: 6, height: 6); Text("Optimistic").font(.caption2) }
            HStack(spacing: 4) { Circle().fill(.indigo).frame(width: 6, height: 6); Text("Average").font(.caption2) }
            HStack(spacing: 4) { Circle().fill(.orange).frame(width: 6, height: 6); Text("Conservative").font(.caption2) }
        }

        Chart {
            // Historical
            ForEach(cachedHistory.suffix(12), id: \.date) { entry in
                LineMark(x: .value("Date", entry.date), y: .value("NW", entry.netWorth))
                    .foregroundStyle(.primary)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }

            // Projections
            ForEach(avgData, id: \.month) { entry in
                let date = Calendar.current.date(byAdding: .month, value: entry.month, to: Date())!
                LineMark(x: .value("Date", date), y: .value("NW", entry.value), series: .value("S", "avg"))
                    .foregroundStyle(.indigo)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 3]))
            }
            ForEach(optData, id: \.month) { entry in
                let date = Calendar.current.date(byAdding: .month, value: entry.month, to: Date())!
                LineMark(x: .value("Date", date), y: .value("NW", entry.value), series: .value("S", "opt"))
                    .foregroundStyle(.green.opacity(0.5))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            ForEach(conData, id: \.month) { entry in
                let date = Calendar.current.date(byAdding: .month, value: entry.month, to: Date())!
                LineMark(x: .value("Date", date), y: .value("NW", entry.value), series: .value("S", "con"))
                    .foregroundStyle(.orange.opacity(0.5))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }

            // Today marker
            RuleMark(x: .value("Today", Date()))
                .foregroundStyle(.secondary.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                .annotation(position: .top) {
                    Text("Today").font(.caption2).foregroundStyle(.secondary)
                }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisValueLabel { if let v = value.as(Double.self) { Text(v.abbreviated).font(.caption2) } }
                AxisGridLine()
            }
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel { if let d = value.as(Date.self) { Text(d.formatted(.dateTime.month(.abbreviated).year(.twoDigits))).font(.caption2) } }
                AxisGridLine()
            }
        }
        .frame(height: 220)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var milestoneSection: some View {
        Section(header: VStack(alignment: .leading, spacing: 2) {
            Text("Milestone Calculator")
            Text("When will you reach your target?")
                .font(.caption).foregroundStyle(.secondary)
        }) {
            HStack {
                Text("Target")
                    .font(.subheadline)
                Spacer()
                HStack(spacing: 2) {
                    Text("$").foregroundStyle(.secondary)
                    TextField("e.g. 1000000", text: $milestoneTarget)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120)
                }
            }

            // Quick targets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickTargets, id: \.self) { target in
                        Button {
                            milestoneTarget = String(target)
                        } label: {
                            Text(Double(target).abbreviated)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(milestoneTarget == String(target) ? Color.indigo : Color(.secondarySystemBackground))
                                .foregroundStyle(milestoneTarget == String(target) ? .white : .primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let milestone = milestoneMonths {
                VStack(spacing: 8) {
                    if let opt = milestone.optimistic {
                        milestoneRow(label: "Optimistic", months: opt, color: .green)
                    }
                    if let avg = milestone.average {
                        milestoneRow(label: "Average", months: avg, color: .indigo)
                    }
                    if let con = milestone.conservative {
                        milestoneRow(label: "Conservative", months: con, color: .orange)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func milestoneRow(label: String, months: Int, color: Color) -> some View {
        let years = months / 12
        let rem = months % 12
        let targetDate = Calendar.current.date(byAdding: .month, value: months, to: Date())!
        let timeStr = years > 0 ? "\(years)y \(rem)m" : "\(rem) months"

        return HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption.weight(.semibold))
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(timeStr).font(.caption.weight(.semibold)).foregroundStyle(color)
                Text(targetDate.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var insightsSection: some View {
        Section("Smart Insights") {
            ForEach(Array(insights.enumerated()), id: \.offset) { _, insight in
                HStack(spacing: 12) {
                    Image(systemName: insight.icon)
                        .font(.title3)
                        .foregroundStyle(insight.color)
                        .frame(width: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(insight.title)
                            .font(.subheadline.weight(.semibold))
                        Text(insight.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}
