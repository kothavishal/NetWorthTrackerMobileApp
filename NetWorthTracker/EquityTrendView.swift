import SwiftUI
import SwiftData
import Charts

struct EquityTrendView: View {
    @Query private var accounts: [Account]
    @State private var selectedAssetIds: Set<UUID> = []
    @State private var selectedChartDate: Date?

    private var linkedAssets: [(asset: Account, liabilities: [Account])] {
        accounts.compactMap { account in
            guard account.category.isAsset else { return nil }
            let liabilityIds = account.linkedLiabilityIdList
            guard !liabilityIds.isEmpty else { return nil }
            let liabilities = liabilityIds.compactMap { id in accounts.first(where: { $0.id == id }) }
            guard !liabilities.isEmpty else { return nil }
            return (asset: account, liabilities: liabilities)
        }
    }

    private var visibleAssets: [(asset: Account, liabilities: [Account])] {
        if selectedAssetIds.isEmpty { return linkedAssets }
        return linkedAssets.filter { selectedAssetIds.contains($0.asset.id) }
    }

    private let palette: [Color] = [.green, .blue, .orange, .pink, .teal, .purple, .cyan, .indigo]

    private func chartColor(for index: Int) -> Color {
        palette[index % palette.count]
    }

    // Combined equity history per asset
    private struct EquityLine: Identifiable {
        let id: UUID
        let name: String
        let history: [(date: Date, equity: Double)]
    }

    private var equityLines: [EquityLine] {
        visibleAssets.map { pair in
            EquityLine(id: pair.asset.id, name: pair.asset.name, history: pair.asset.equityHistory(liabilities: pair.liabilities))
        }
    }

    private var totalEquity: Double {
        visibleAssets.reduce(0) { $0 + ($1.asset.balance - $1.liabilities.reduce(0) { $0 + $1.balance }) }
    }

    private var equityLabel: String {
        if selectedAssetIds.isEmpty || visibleAssets.count == linkedAssets.count {
            return "Total Equity"
        } else if visibleAssets.count == 1 {
            return "\(visibleAssets[0].asset.name) Equity"
        } else {
            return "\(visibleAssets.count) Accounts Equity"
        }
    }

    private var allDates: [Date] {
        Set(equityLines.flatMap { $0.history.map(\.date) }).sorted()
    }

    private struct ChartEntry: Identifiable {
        let id = UUID()
        let name: String
        let date: Date
        let value: Double
    }

    private var chartData: [ChartEntry] {
        equityLines.flatMap { line in
            line.history.map { ChartEntry(name: line.name, date: $0.date, value: $0.equity) }
        }
    }

    private var allValues: [Double] { chartData.map(\.value) }
    private var minValue: Double {
        let lo = allValues.min() ?? 0; let hi = allValues.max() ?? 0
        return lo == hi ? lo - 100 : lo - (hi - lo) * 0.05
    }
    private var maxValue: Double {
        let lo = allValues.min() ?? 0; let hi = allValues.max() ?? 0
        return lo == hi ? hi + 100 : hi + (hi - lo) * 0.05
    }

    var body: some View {
        NavigationStack {
            EquityTrendContentView()
                .navigationTitle("Equity")
                .listStyle(.plain)
        }
    }

    private func toggleAsset(_ id: UUID) {
        if selectedAssetIds.isEmpty {
            // Going from "All" to specific: select all then toggle
            selectedAssetIds = Set(linkedAssets.map(\.asset.id))
        }
        if selectedAssetIds.contains(id) {
            selectedAssetIds.remove(id)
            if selectedAssetIds.isEmpty { selectedAssetIds = [] }
        } else {
            selectedAssetIds.insert(id)
        }
        // If all selected, reset to empty (= All)
        if selectedAssetIds.count == linkedAssets.count {
            selectedAssetIds = []
        }
    }

    private func chipButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(isSelected ? Color.indigo : Color(.secondarySystemBackground))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Equity Content (embeddable without NavigationStack)

struct EquityTrendContentView: View {
    @Query private var accounts: [Account]
    @State private var selectedAssetIds: Set<UUID> = []
    @State private var selectedChartDate: Date?
    @State private var chartPage: Int = 0
    @State private var selectedPieAsset: UUID? = nil
    @State private var selectedAngle: Double? = nil

    private var linkedAssets: [(asset: Account, liabilities: [Account])] {
        accounts.compactMap { account in
            guard account.category.isAsset else { return nil }
            let liabilityIds = account.linkedLiabilityIdList
            guard !liabilityIds.isEmpty else { return nil }
            let liabilities = liabilityIds.compactMap { id in accounts.first(where: { $0.id == id }) }
            guard !liabilities.isEmpty else { return nil }
            return (asset: account, liabilities: liabilities)
        }
    }

    private var visibleAssets: [(asset: Account, liabilities: [Account])] {
        if selectedAssetIds.isEmpty { return linkedAssets }
        return linkedAssets.filter { selectedAssetIds.contains($0.asset.id) }
    }

    private let palette: [Color] = [.green, .blue, .orange, .pink, .teal, .purple, .cyan, .indigo]

    private func chartColor(for index: Int) -> Color {
        palette[index % palette.count]
    }

    private struct EquityLine: Identifiable {
        let id: UUID
        let name: String
        let history: [(date: Date, equity: Double)]
    }

    private var equityLines: [EquityLine] {
        visibleAssets.map { pair in
            EquityLine(id: pair.asset.id, name: pair.asset.name, history: pair.asset.equityHistory(liabilities: pair.liabilities))
        }
    }

    private var totalEquity: Double {
        visibleAssets.reduce(0) { $0 + ($1.asset.balance - $1.liabilities.reduce(0) { $0 + $1.balance }) }
    }

    private var equityLabel: String {
        if selectedAssetIds.isEmpty || visibleAssets.count == linkedAssets.count {
            return "Total Equity"
        } else if visibleAssets.count == 1 {
            return "\(visibleAssets[0].asset.name) Equity"
        } else {
            return "\(visibleAssets.count) Accounts Equity"
        }
    }

    private var allDates: [Date] {
        Set(equityLines.flatMap { $0.history.map(\.date) }).sorted()
    }

    private struct ChartEntry: Identifiable {
        let id = UUID()
        let name: String
        let date: Date
        let value: Double
    }

    private var chartData: [ChartEntry] {
        equityLines.flatMap { line in
            line.history.map { ChartEntry(name: line.name, date: $0.date, value: $0.equity) }
        }
    }

    private var allValues: [Double] { chartData.map(\.value) }
    private var minValue: Double {
        let lo = allValues.min() ?? 0; let hi = allValues.max() ?? 0
        return lo == hi ? lo - 100 : lo - (hi - lo) * 0.05
    }
    private var maxValue: Double {
        let lo = allValues.min() ?? 0; let hi = allValues.max() ?? 0
        return lo == hi ? hi + 100 : hi + (hi - lo) * 0.05
    }

    // MARK: - Pie Chart Data

    private var equityByAsset: [(id: UUID, name: String, equity: Double)] {
        let data = visibleAssets.map { pair in
            let eq = pair.asset.balance - pair.liabilities.reduce(0) { $0 + $1.balance }
            return (id: pair.asset.id, name: pair.asset.name, equity: max(eq, 0))
        }
        return data.filter { $0.equity > 0 }.sorted { $0.equity > $1.equity }
    }

    private var pieTotal: Double {
        equityByAsset.reduce(0) { $0 + $1.equity }
    }

    private func findPieAsset(by angleValue: Double) -> UUID? {
        var cumulative = 0.0
        for entry in equityByAsset {
            cumulative += entry.equity
            if angleValue <= cumulative { return entry.id }
        }
        return equityByAsset.last?.id
    }

    private var selectedPieEntry: (id: UUID, name: String, equity: Double, index: Int)? {
        guard let id = selectedPieAsset,
              let idx = equityByAsset.firstIndex(where: { $0.id == id }) else { return nil }
        let e = equityByAsset[idx]
        return (id: e.id, name: e.name, equity: e.equity, index: idx)
    }

    var body: some View {
        List {
            if linkedAssets.isEmpty {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "house.and.flag")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                        Text("No Linked Accounts")
                            .font(.headline)
                        Text("Edit an asset account and link a liability (mortgage, loan) to track equity.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            } else {
                Section {
                    NavigationLink {
                        EquityTotalHistoryView(linkedAssets: visibleAssets)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "house.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(equityLabel)
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(totalEquity.formatted(.currency(code: "USD")))
                                    .font(.system(size: 28, weight: .bold, design: .rounded))
                                    .foregroundStyle(totalEquity >= 0 ? Color.green : Color.red)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 4)

                    if linkedAssets.count >= 2 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                chipButton(title: "All", isSelected: selectedAssetIds.isEmpty) {
                                    selectedAssetIds = []
                                }
                                ForEach(Array(linkedAssets.enumerated()), id: \.element.asset.id) { index, pair in
                                    let isSelected = selectedAssetIds.contains(pair.asset.id)
                                    chipButton(title: pair.asset.name, isSelected: isSelected || selectedAssetIds.isEmpty) {
                                        toggleAsset(pair.asset.id)
                                    }
                                }
                            }
                        }
                    }

                    // Pie chart (Allocation)
                    if (allDates.count >= 2 || equityByAsset.count >= 2) && chartPage == 0 && equityByAsset.count >= 2 {
                        ZStack {
                            Chart(Array(equityByAsset.enumerated()), id: \.element.id) { index, entry in
                                SectorMark(
                                    angle: .value("Equity", entry.equity),
                                    innerRadius: .ratio(0.55),
                                    outerRadius: selectedPieAsset == entry.id ? .ratio(1.0) : .ratio(0.92),
                                    angularInset: 1.5
                                )
                                .foregroundStyle(chartColor(for: index).opacity(selectedPieAsset == nil || selectedPieAsset == entry.id ? 1.0 : 0.4))
                                .cornerRadius(4)
                            }
                            .chartLegend(.hidden)
                            .chartXAxis(.hidden)
                            .chartYAxis(.hidden)
                            .chartAngleSelection(value: $selectedAngle)
                            .onChange(of: selectedAngle) { _, newValue in
                                if let angle = newValue {
                                    withAnimation(.easeInOut(duration: 0.15)) { selectedPieAsset = findPieAsset(by: angle) }
                                } else {
                                    withAnimation(.easeInOut(duration: 0.15)) { selectedPieAsset = nil }
                                }
                            }
                            .onTapGesture {
                                withAnimation { selectedPieAsset = nil; selectedAngle = nil }
                            }
                            .frame(height: 160)

                            if let selected = selectedPieEntry {
                                VStack(spacing: 2) {
                                    Text(selected.name)
                                        .font(.caption.weight(.semibold))
                                    Text(selected.equity.formatted(.currency(code: "USD")))
                                        .font(.caption2.weight(.bold))
                                    Text(pieTotal > 0 ? "\(Int((selected.equity / pieTotal) * 100))%" : "")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .allowsHitTesting(false)
                            }
                        }

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                            ForEach(Array(equityByAsset.enumerated()), id: \.element.id) { index, entry in
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(chartColor(for: index))
                                        .frame(width: 8, height: 8)
                                    Text(entry.name)
                                        .font(.caption2)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(entry.equity.abbreviated) · \(pieTotal > 0 ? "\(Int((entry.equity / pieTotal) * 100))%" : "0%")")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    // Trend chart
                    if (allDates.count >= 2 || equityByAsset.count >= 2) && chartPage == 1 && allDates.count >= 2 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Array(visibleAssets.enumerated()), id: \.element.asset.id) { index, pair in
                                    HStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 2).fill(chartColor(for: index)).frame(width: 14, height: 3)
                                        Text(pair.asset.name).font(.caption2)
                                    }
                                }
                            }
                        }

                        Chart {
                            ForEach(Array(equityLines.enumerated()), id: \.element.id) { index, line in
                                ForEach(line.history, id: \.date) { entry in
                                    LineMark(
                                        x: .value("Date", entry.date),
                                        y: .value("Equity", entry.equity),
                                        series: .value("Asset", line.name)
                                    )
                                    .foregroundStyle(chartColor(for: index))
                                    .interpolationMethod(.catmullRom)
                                    .lineStyle(StrokeStyle(lineWidth: 2))

                                    PointMark(x: .value("Date", entry.date), y: .value("Equity", entry.equity))
                                        .foregroundStyle(chartColor(for: index))
                                        .symbolSize(20)
                                }
                            }

                            if let selectedChartDate,
                               let nearest = nearestDate(to: selectedChartDate, in: allDates) {
                                RuleMark(x: .value("Date", nearest))
                                    .foregroundStyle(Color.secondary.opacity(0.35))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(nearest.formatted(date: .abbreviated, time: .omitted))
                                                .font(.caption2).foregroundStyle(.secondary)
                                            ForEach(Array(equityLines.enumerated()), id: \.element.id) { index, line in
                                                if let entry = line.history.first(where: { $0.date == nearest }) {
                                                    HStack(spacing: 6) {
                                                        Circle().fill(chartColor(for: index)).frame(width: 6, height: 6)
                                                        Text(line.name).font(.caption2)
                                                        Spacer()
                                                        Text(entry.equity.abbreviated).font(.caption.weight(.semibold))
                                                    }
                                                }
                                            }
                                        }
                                        .padding(8).frame(minWidth: 150)
                                        .background(Color(.systemBackground))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2), lineWidth: 1))
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                            }
                        }
                        .chartLegend(.hidden)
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
                        .chartYScale(domain: minValue...maxValue)
                        .frame(height: 220)
                        .padding(.vertical, 8)
                        .chartOverlay { proxy in
                            GeometryReader { geometry in
                                Rectangle().fill(Color.clear).contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .onChanged { value in
                                                guard let plotFrame = proxy.plotFrame else { return }
                                                let frame = geometry[plotFrame]
                                                let x = value.location.x - frame.origin.x
                                                guard x >= 0, x <= proxy.plotSize.width,
                                                      let date: Date = proxy.value(atX: x) else { return }
                                                selectedChartDate = date
                                            }
                                            .onEnded { _ in selectedChartDate = nil }
                                    )
                            }
                        }
                    }

                    // Allocation / Trends toggle
                    if allDates.count >= 2 && equityByAsset.count >= 2 {
                        HStack(spacing: 16) {
                            Button { withAnimation { chartPage = 0 } } label: {
                                Text("Allocation")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(chartPage == 0 ? Color.indigo : Color.secondary)
                            }
                            Button { withAnimation { chartPage = 1 } } label: {
                                Text("Trends")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(chartPage == 1 ? Color.indigo : Color.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                }

                Section("Accounts") {
                    ForEach(visibleAssets, id: \.asset.id) { pair in
                        NavigationLink {
                            EquityDetailView(asset: pair.asset, liabilities: pair.liabilities)
                        } label: {
                            EquityPairRow(asset: pair.asset, liabilities: pair.liabilities)
                        }
                    }

                    if !visibleAssets.isEmpty {
                        NavigationLink {
                            EquityTotalHistoryView(linkedAssets: visibleAssets)
                        } label: {
                            HStack {
                                Text("Total")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                Spacer()
                                Text(totalEquity.formatted(.currency(code: "USD")))
                                    .font(.subheadline)
                                    .fontWeight(.bold)
                                    .foregroundStyle(totalEquity >= 0 ? Color.green : Color.red)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func toggleAsset(_ id: UUID) {
        if selectedAssetIds.isEmpty {
            selectedAssetIds = Set(linkedAssets.map(\.asset.id))
        }
        if selectedAssetIds.contains(id) {
            selectedAssetIds.remove(id)
            if selectedAssetIds.isEmpty { selectedAssetIds = [] }
        } else {
            selectedAssetIds.insert(id)
        }
        if selectedAssetIds.count == linkedAssets.count { selectedAssetIds = [] }
    }

    private func chipButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(isSelected ? Color.indigo : Color(.secondarySystemBackground))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Equity Total History View

struct EquityTotalHistoryView: View {
    let linkedAssets: [(asset: Account, liabilities: [Account])]
    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var customComparisonDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var chartTimePeriod: ChartTimePeriod = .all

    private var currentEquity: Double {
        linkedAssets.reduce(0) { $0 + ($1.asset.balance - $1.liabilities.reduce(0) { $0 + $1.balance }) }
    }

    private var equityHistory: [(date: Date, total: Double)] {
        let allDates = Set(
            linkedAssets.flatMap { pair in
                pair.asset.snapshots.map { Calendar.current.startOfDay(for: $0.date) } +
                pair.liabilities.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } }
            }
        ).sorted()

        let assetData = linkedAssets.map { pair in
            (assetSorted: pair.asset.sortedSnapshots,
             liabSorted: pair.liabilities.map { $0.sortedSnapshots })
        }

        return allDates.map { date in
            let total = assetData.reduce(0.0) { sum, data in
                var assetBal = 0.0
                for s in data.assetSorted {
                    if Calendar.current.startOfDay(for: s.date) <= date { assetBal = s.balance }
                    else { break }
                }
                var liabBal = 0.0
                for sorted in data.liabSorted {
                    var bal = 0.0
                    for s in sorted {
                        if Calendar.current.startOfDay(for: s.date) <= date { bal = s.balance }
                        else { break }
                    }
                    liabBal += bal
                }
                return sum + (assetBal - liabBal)
            }
            return (date: date, total: total)
        }
    }

    private func historyChange(for entry: (date: Date, total: Double)) -> (label: String, positive: Bool)? {
        guard let idx = equityHistory.firstIndex(where: { $0.date == entry.date }) else { return nil }
        let current = entry.total

        let reference: Double?
        switch comparisonPeriod {
        case .previousEntry:
            reference = idx > 0 ? equityHistory[idx - 1].total : nil
        case .initialValue:
            reference = idx > 0 ? equityHistory.first?.total : nil
        case .principal:
            let p = linkedAssets.reduce(0.0) { $0 + ($1.asset.principal - $1.liabilities.reduce(0.0) { $0 + $1.principal }) }
            reference = p == 0 ? nil : p
        case .lastMonth:
            let refDate = Calendar.current.date(byAdding: .month, value: -1, to: entry.date)!
            reference = equityHistory.last(where: { $0.date <= refDate })?.total
        case .lastQuarter:
            let refDate = Calendar.current.date(byAdding: .month, value: -3, to: entry.date)!
            reference = equityHistory.last(where: { $0.date <= refDate })?.total
        case .ytd:
            let startOfYear = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: entry.date))!
            reference = equityHistory.last(where: { $0.date <= startOfYear })?.total
        case .lastYear:
            let refDate = Calendar.current.date(byAdding: .year, value: -1, to: entry.date)!
            reference = equityHistory.last(where: { $0.date <= refDate })?.total
        case .customDate:
            reference = equityHistory.last(where: { $0.date <= customComparisonDate })?.total
        }

        guard let reference else { return nil }
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        return (label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(pct)))%)", positive: diff >= 0)
    }

    /// Header change — reflects the chart's time period
    private var headerChange: (label: String, positive: Bool)? {
        guard let last = equityHistory.last else { return nil }
        let current = last.total

        let reference: Double?
        if chartTimePeriod == .prev {
            guard equityHistory.count >= 2 else { return nil }
            reference = equityHistory[equityHistory.count - 2].total
        } else if let startDate = chartTimePeriod.startDate {
            reference = equityHistory.first(where: { $0.date >= startDate })?.total
                ?? equityHistory.last(where: { $0.date <= startDate })?.total
        } else {
            reference = equityHistory.first?.total
        }

        guard let reference, reference != current else { return nil }
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(pct)))%) · \(chartTimePeriod.rawValue)",
            positive: diff >= 0
        )
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 4) {
                    Text("Total Equity")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(currentEquity.formatted(.currency(code: "USD")))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(currentEquity >= 0 ? Color.green : Color.red)
                    if let change = headerChange {
                        Text(change.label)
                            .font(.caption)
                            .foregroundStyle(change.positive ? Color.green : Color.red)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            if equityHistory.count >= 2 {
                Section {
                    NetWorthChartSection(
                        history: equityHistory.map { (date: $0.date, netWorth: $0.total) },
                        timePeriod: $chartTimePeriod
                    )
                }
            }

            Section(header: HStack {
                Text("History")
                Spacer()
                Menu {
                    ForEach(ComparisonPeriod.accountComparisonCases, id: \.self) { period in
                        Button {
                            comparisonPeriod = period
                        } label: {
                            HStack {
                                Text(period.rawValue)
                                if period == comparisonPeriod {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("vs")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                        Text(comparisonPeriod == .customDate ? customComparisonDate.formatted(date: .abbreviated, time: .omitted) : comparisonPeriod.shortLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.indigo)
                            .textCase(nil)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.indigo)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.indigo.opacity(0.1))
                    .clipShape(Capsule())
                }
            }) {
                if comparisonPeriod == .customDate {
                    DatePicker("Compare from", selection: $customComparisonDate, displayedComponents: .date)
                        .font(.caption)
                }
                ForEach(equityHistory.reversed(), id: \.date) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.subheadline)
                            if let change = historyChange(for: entry) {
                                Text(change.label)
                                    .font(.caption)
                                    .foregroundStyle(change.positive ? Color.green : Color.red)
                            }
                        }
                        Spacer()
                        Text(entry.total.formatted(.currency(code: "USD")))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(entry.total >= 0 ? Color.green : Color.red)
                    }
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .listStyle(.plain)
    }
}

// MARK: - Equity Pair Row

struct EquityPairRow: View {
    let asset: Account
    let liabilities: [Account]

    private var totalLiability: Double {
        liabilities.reduce(0) { $0 + $1.balance }
    }

    private var equity: Double {
        asset.balance - totalLiability
    }

    private var equityHistory: [(date: Date, equity: Double)] {
        asset.equityHistory(liabilities: liabilities)
    }

    private var equityChange: (label: String, positive: Bool)? {
        guard equityHistory.count >= 2 else { return nil }
        let first = equityHistory.first!.equity
        let last = equityHistory.last!.equity
        let diff = last - first
        let pct = first != 0 ? (diff / first) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        return (label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%)", positive: diff >= 0)
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(asset.category.emoji) \(asset.name)")
                    .font(.subheadline.weight(.semibold))
                ForEach(liabilities) { liability in
                    HStack(spacing: 4) {
                        Text("↔").foregroundStyle(.secondary)
                        Text("\(liability.category.emoji) \(liability.name)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let change = equityChange {
                    Text(change.label)
                        .font(.caption)
                        .foregroundStyle(change.positive ? Color.green : Color.red)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(equity.formatted(.currency(code: "USD")))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(equity >= 0 ? Color.green : Color.red)
                Text("Equity")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Equity Detail View

struct EquityDetailView: View {
    let asset: Account
    let liabilities: [Account]
    @State private var selectedChartDate: Date?
    @State private var cachedHistory: [(date: Date, equity: Double)] = []
    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var customComparisonDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var timePeriod: ChartTimePeriod = .all
    @State private var selectedBenchmarks: Set<Benchmark> = []
    @State private var benchmarkDataMap: [Benchmark: [(date: Date, value: Double)]] = [:]
    @State private var benchmarkLoading = false
    @State private var benchmarkError: String? = nil
    @State private var showingPaywall = false
    @EnvironmentObject var storeManager: StoreManager

    private var equityHistory: [(date: Date, equity: Double)] { cachedHistory }

    /// Equity history filtered by the chart time period
    private var filteredEquityHistory: [(date: Date, equity: Double)] {
        if timePeriod == .prev {
            return Array(cachedHistory.suffix(2))
        }
        guard let start = timePeriod.startDate else { return cachedHistory }
        return cachedHistory.filter { $0.date >= start }
    }

    private var totalLiability: Double {
        liabilities.reduce(0) { $0 + $1.balance }
    }

    private var currentEquity: Double { cachedHistory.last?.equity ?? 0 }

    /// Header change — reflects chart time period
    private var equityChange: (label: String, positive: Bool)? {
        guard let last = cachedHistory.last else { return nil }
        let current = last.equity

        let reference: Double?
        if timePeriod == .prev {
            guard cachedHistory.count >= 2 else { return nil }
            reference = cachedHistory[cachedHistory.count - 2].equity
        } else if let startDate = timePeriod.startDate {
            reference = cachedHistory.first(where: { $0.date >= startDate })?.equity
                ?? cachedHistory.last(where: { $0.date <= startDate })?.equity
        } else {
            reference = cachedHistory.first?.equity
        }

        guard let reference, reference != current else { return nil }
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        return (label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%) · \(timePeriod.rawValue)", positive: diff >= 0)
    }

    private var equityTrendColor: Color {
        guard cachedHistory.count >= 2 else { return .green }
        return cachedHistory.last!.equity >= cachedHistory.first!.equity ? .green : .red
    }

    private var minEquity: Double {
        let lo = filteredEquityHistory.map(\.equity).min() ?? 0
        let hi = filteredEquityHistory.map(\.equity).max() ?? 0
        return lo == hi ? lo - 100 : lo - (hi - lo) * 0.05
    }

    private var maxEquity: Double {
        let lo = filteredEquityHistory.map(\.equity).min() ?? 0
        let hi = filteredEquityHistory.map(\.equity).max() ?? 0
        return lo == hi ? hi + 100 : hi + (hi - lo) * 0.05
    }

    private var selectedEquityEntry: (date: Date, equity: Double)? {
        guard let selectedChartDate,
              let nearest = nearestDate(to: selectedChartDate, in: equityHistory.map(\.date)) else { return nil }
        return equityHistory.first(where: { $0.date == nearest })
    }

    // MARK: - Benchmark Comparison

    private let benchmarkPalette: [Color] = [
        .indigo, .orange, .pink, .teal, .purple, .cyan, .mint, .brown, .yellow, .red
    ]

    private func benchmarkColor(for benchmark: Benchmark) -> Color {
        let sorted = selectedBenchmarks.sorted { $0.rawValue < $1.rawValue }
        guard let idx = sorted.firstIndex(of: benchmark) else { return .gray }
        return benchmarkPalette[idx % benchmarkPalette.count]
    }

    private var showBenchmark: Bool { !selectedBenchmarks.isEmpty }

    /// Starting equity for the visible period — used as the hypothetical investment amount
    private var startingEquity: Double {
        filteredEquityHistory.first?.equity ?? 0
    }

    /// Legend subtitle explaining what the benchmark line represents
    private var benchmarkLegendText: String {
        if supportsCashFlowBenchmark {
            let label = asset.category.principalLabel.lowercased()
            let hasTax = asset.snapshots.contains { $0.propertyTax > 0 }
            let suffix = hasTax ? " + taxes" : ""
            return "If \(label) + all payments\(suffix) went into each instead"
        } else {
            let amount = startingEquity.formatted(.currency(code: "USD"))
            return "If you invested \(amount) in each"
        }
    }

    private var allBenchmarkDollarValues: [Double] {
        benchmarkDataMap.values.flatMap { $0.map(\.value) }
    }

    private var comparisonMin: Double {
        let eqVals = filteredEquityHistory.map(\.equity)
        let all = eqVals + allBenchmarkDollarValues
        let lo = all.min() ?? 0
        let hi = all.max() ?? 0
        if lo == hi { return lo - 100 }
        return lo - (hi - lo) * 0.05
    }

    private var comparisonMax: Double {
        let eqVals = filteredEquityHistory.map(\.equity)
        let all = eqVals + allBenchmarkDollarValues
        let lo = all.min() ?? 0
        let hi = all.max() ?? 0
        if lo == hi { return hi + 100 }
        return hi + (hi - lo) * 0.05
    }

    private func loadBenchmarkData() {
        guard let startDate = filteredEquityHistory.first?.date,
              let endDate = filteredEquityHistory.last?.date else { return }
        let benchmarks = selectedBenchmarks
        let useCashFlow = supportsCashFlowBenchmark
        let initial = useCashFlow ? asset.principal : startingEquity
        let contribs = useCashFlow ? cashFlowContributions : []
        guard !benchmarks.isEmpty else {
            benchmarkDataMap = [:]
            return
        }
        // Need at least some investable amount
        let totalInvested = initial + contribs.reduce(0) { $0 + $1.amount }
        guard totalInvested > 0 else {
            benchmarkDataMap = [:]
            return
        }
        benchmarkLoading = true
        benchmarkError = nil
        Task {
            var newMap: [Benchmark: [(date: Date, value: Double)]] = [:]
            var firstError: String? = nil
            for benchmark in benchmarks {
                do {
                    let data: [(date: Date, value: Double)]
                    if useCashFlow {
                        data = try await BenchmarkService.shared.growthValuesWithContributions(
                            for: benchmark,
                            initialAmount: initial,
                            contributions: contribs,
                            from: startDate,
                            to: endDate
                        )
                    } else {
                        data = try await BenchmarkService.shared.growthValues(
                            for: benchmark,
                            startingAmount: initial,
                            from: startDate,
                            to: endDate
                        )
                    }
                    newMap[benchmark] = data
                } catch {
                    if firstError == nil { firstError = "\(benchmark.displayName): \(error.localizedDescription)" }
                }
            }
            await MainActor.run {
                benchmarkDataMap = newMap
                benchmarkError = firstError
                benchmarkLoading = false
            }
        }
    }

    /// Whether this equity view should model a cash-flow benchmark
    /// (down payment + monthly payments + property taxes) rather than a
    /// flat starting amount.
    private var supportsCashFlowBenchmark: Bool {
        asset.principal > 0 && !cashFlowContributions.isEmpty
    }

    /// Contribution stream representing the full cash outlay of ownership:
    /// - Monthly payments (+ extra principal) from linked liabilities
    /// - Property taxes recorded on the asset's own snapshots
    ///
    /// Falls back to deriving payment from mortgage balance decreases
    /// when the user hasn't entered payment values explicitly.
    private var cashFlowContributions: [(date: Date, amount: Double)] {
        guard let startDate = filteredEquityHistory.first?.date,
              let endDate = filteredEquityHistory.last?.date else { return [] }

        var all: [(date: Date, amount: Double)] = []

        // Mortgage / loan payments (+ extra principal) from linked liabilities
        for liability in liabilities {
            let sorted = liability.sortedSnapshots
            guard sorted.count >= 2 else { continue }

            let hasExplicit = sorted.contains { $0.payment > 0 || $0.extraPrincipal > 0 }

            if hasExplicit {
                for s in sorted where (s.payment > 0 || s.extraPrincipal > 0) &&
                                      s.date >= startDate &&
                                      s.date <= endDate {
                    all.append((date: s.date, amount: s.payment + s.extraPrincipal))
                }
            } else {
                for i in 1..<sorted.count {
                    let prev = sorted[i - 1]
                    let curr = sorted[i]
                    let paydown = prev.balance - curr.balance
                    if paydown > 0, curr.date >= startDate, curr.date <= endDate {
                        all.append((date: curr.date, amount: paydown))
                    }
                }
            }
        }

        // Property taxes from the asset's own snapshots
        for s in asset.sortedSnapshots where s.propertyTax > 0 &&
                                             s.date >= startDate &&
                                             s.date <= endDate {
            all.append((date: s.date, amount: s.propertyTax))
        }

        return all.sorted { $0.date < $1.date }
    }

    private func toggleBenchmark(_ benchmark: Benchmark) {
        if selectedBenchmarks.contains(benchmark) {
            selectedBenchmarks.remove(benchmark)
            benchmarkDataMap.removeValue(forKey: benchmark)
        } else {
            selectedBenchmarks.insert(benchmark)
            loadBenchmarkData()
        }
    }

    // MARK: - Investment Summary

    /// Short label for the asset's equity row in the summary card.
    /// Uses the asset's own name so the row reflects what was invested in.
    private var equityLabelForSummary: String {
        asset.name
    }

    /// Total cash outlay: down payment + all payments + extra principal + property taxes.
    /// Only meaningful when we can model the cash flow (property / vehicle equity).
    private var totalCashInvested: Double {
        guard supportsCashFlowBenchmark else { return 0 }
        return asset.principal + cashFlowContributions.reduce(0) { $0 + $1.amount }
    }

    /// Current-equity growth vs total cash invested
    private var equityGrowthVsInvested: (label: String, positive: Bool)? {
        guard totalCashInvested > 0 else { return nil }
        let diff = currentEquity - totalCashInvested
        let pct = (diff / totalCashInvested) * 100
        let sign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%)",
            positive: diff >= 0
        )
    }

    /// Total-contributed-relative benchmark summary
    private func benchmarkSummary(for benchmark: Benchmark) -> (current: Double, label: String, positive: Bool)? {
        guard let data = benchmarkDataMap[benchmark],
              let last = data.last,
              totalCashInvested > 0 else { return nil }
        let diff = last.value - totalCashInvested
        let pct = (diff / totalCashInvested) * 100
        let sign = diff >= 0 ? "+" : ""
        return (
            current: last.value,
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%)",
            positive: diff >= 0
        )
    }

    @ViewBuilder
    private func investmentRow(
        swatch: AnyView,
        label: String,
        invested: Double,
        currentValue: Double?,
        change: (label: String, positive: Bool)?,
        loading: Bool = false
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            // Column 1: Asset (swatch + name) — flexes
            HStack(spacing: 6) {
                swatch
                Text(label)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Column 2: Invested — fixed width
            Text(invested.abbreviated)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            // Column 3: Value — fixed width
            if loading {
                Text("…")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .trailing)
            } else if let currentValue {
                Text(currentValue.abbreviated)
                    .font(.caption.weight(.bold))
                    .frame(width: 64, alignment: .trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else {
                Text("—")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .trailing)
            }

            // Column 4: Change — wider fixed width so "+$145K (+51.8%)" fits
            if loading {
                Text("—")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(width: 120, alignment: .center)
            } else if let change {
                Text(change.label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(change.positive ? Color.green : Color.red)
                    .frame(width: 120, alignment: .center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text("—")
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(width: 120, alignment: .center)
            }
        }
    }

    var body: some View {
        List {
            // Summary
            Section {
                VStack(spacing: 8) {
                    Text("\(asset.category.emoji) \(asset.name)")
                        .font(.title3.weight(.bold))
                    ForEach(liabilities) { liability in
                        HStack(spacing: 4) {
                            Text("↔").foregroundStyle(.secondary)
                            Text("\(liability.category.emoji) \(liability.name)")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Text(currentEquity.formatted(.currency(code: "USD")))
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(currentEquity >= 0 ? Color.green : Color.red)
                    HStack(spacing: 20) {
                        VStack(spacing: 2) {
                            Text("Asset").font(.caption2).foregroundStyle(.secondary)
                            Text(asset.balance.formatted(.currency(code: "USD")))
                                .font(.caption.weight(.semibold)).foregroundStyle(.green)
                        }
                        VStack(spacing: 2) {
                            Text("Loans").font(.caption2).foregroundStyle(.secondary)
                            Text(totalLiability.formatted(.currency(code: "USD")))
                                .font(.caption.weight(.semibold)).foregroundStyle(.red)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            // Investment Summary — total invested vs current value for
            // each line (equity + selected benchmarks), in a row-per-line layout
            if supportsCashFlowBenchmark, totalCashInvested > 0 {
                Section {
                    VStack(spacing: 0) {
                        Divider()

                        VStack(spacing: 10) {
                            // Column headers — Asset | Invested | Value | Change
                            // Asset/Invested/Value are sized to fit their short text;
                            // Change takes the remaining space so "+$145K (+51.8%)" fits.
                            HStack(spacing: 8) {
                                Text("Asset")
                                    .font(.caption2).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("Invested")
                                    .font(.caption2).foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .trailing)
                                Text("Value")
                                    .font(.caption2).foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .trailing)
                                Text("Change")
                                    .font(.caption2).foregroundStyle(.secondary)
                                    .frame(width: 120, alignment: .center)
                            }

                            // Equity row
                            investmentRow(
                                swatch: AnyView(Circle().fill(equityTrendColor).frame(width: 8, height: 8)),
                                label: equityLabelForSummary,
                                invested: totalCashInvested,
                                currentValue: currentEquity,
                                change: equityGrowthVsInvested
                            )

                            // Benchmark rows (when comparing)
                            if showBenchmark {
                                ForEach(selectedBenchmarks.sorted { $0.rawValue < $1.rawValue }) { benchmark in
                                    let summary = benchmarkSummary(for: benchmark)
                                    investmentRow(
                                        swatch: AnyView(
                                            RoundedRectangle(cornerRadius: 1.5)
                                                .fill(benchmarkColor(for: benchmark))
                                                .frame(width: 14, height: 3)
                                        ),
                                        label: benchmark.displayName,
                                        invested: totalCashInvested,
                                        currentValue: summary?.current,
                                        change: summary.map { (label: $0.label, positive: $0.positive) },
                                        loading: benchmarkLoading && summary == nil
                                    )
                                }
                            }
                        }
                        .padding(.vertical, 10)

                        Divider()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .padding(.horizontal, 16)
                }
            }

            // Chart
            if equityHistory.count >= 2 {
                Section(header: HStack {
                    Text(showBenchmark ? "Growth Comparison" : "Equity Trend")
                        .lineLimit(1)
                    Spacer()
                    Menu {
                        if showBenchmark {
                            Button {
                                selectedBenchmarks = []
                                benchmarkDataMap = [:]
                            } label: {
                                Label("Clear All", systemImage: "xmark.circle")
                            }
                            Divider()
                        }
                        ForEach(BenchmarkCategory.allCases, id: \.self) { category in
                            Section(category.rawValue) {
                                ForEach(category.benchmarks) { benchmark in
                                    Button {
                                        if storeManager.isPremium || benchmark.isFree {
                                            toggleBenchmark(benchmark)
                                        } else {
                                            showingPaywall = true
                                        }
                                    } label: {
                                        HStack {
                                            Text(benchmark.displayName)
                                            Spacer()
                                            if selectedBenchmarks.contains(benchmark) {
                                                Image(systemName: "checkmark")
                                            } else if !storeManager.isPremium && !benchmark.isFree {
                                                Image(systemName: "lock.fill")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: showBenchmark ? "chart.line.uptrend.xyaxis.circle.fill" : "chart.line.uptrend.xyaxis.circle")
                                .font(.caption)
                            Text(showBenchmark ? "\(selectedBenchmarks.count) selected" : "Compare")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(showBenchmark ? Color.white : Color.indigo)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(showBenchmark ? Color.indigo : Color.indigo.opacity(0.1))
                        .clipShape(Capsule())
                    }
                }) {
                    ChartTimePeriodPicker(selected: $timePeriod)
                    if let change = equityChange {
                        Text(change.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(change.positive ? Color.green : Color.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    equityChart
                }
                .onChange(of: timePeriod) { _, _ in
                    if showBenchmark { loadBenchmarkData() }
                }
            }

            // History
            Section(header: HStack {
                Text("Equity History")
                Spacer()
                Menu {
                    ForEach(ComparisonPeriod.accountComparisonCases, id: \.self) { period in
                        Button {
                            comparisonPeriod = period
                        } label: {
                            HStack {
                                Text(period.rawValue)
                                if period == comparisonPeriod {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("vs")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                        Text(comparisonPeriod == .customDate ? customComparisonDate.formatted(date: .abbreviated, time: .omitted) : comparisonPeriod.shortLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.indigo)
                            .textCase(nil)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.indigo)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.indigo.opacity(0.1))
                    .clipShape(Capsule())
                }
            }) {
                if comparisonPeriod == .customDate {
                    DatePicker("Compare from", selection: $customComparisonDate, displayedComponents: .date)
                        .font(.caption)
                }
                ForEach(equityHistory.reversed(), id: \.date) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.subheadline).foregroundStyle(.secondary)
                            if let change = equityRowChange(for: entry) {
                                Text(change.label)
                                    .font(.caption)
                                    .foregroundStyle(change.positive ? Color.green : Color.red)
                            }
                        }
                        Spacer()
                        Text(entry.equity.formatted(.currency(code: "USD")))
                            .font(.subheadline).fontWeight(.medium)
                            .foregroundStyle(entry.equity >= 0 ? Color.green : Color.red)
                    }
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .listStyle(.plain)
        .onAppear {
            if cachedHistory.isEmpty {
                cachedHistory = asset.equityHistory(liabilities: liabilities)
            }
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallView()
        }
    }

    private func equityRowChange(for entry: (date: Date, equity: Double)) -> (label: String, positive: Bool)? {
        guard let idx = cachedHistory.firstIndex(where: { $0.date == entry.date }) else { return nil }
        let current = entry.equity

        let reference: Double?
        switch comparisonPeriod {
        case .previousEntry:
            reference = idx > 0 ? cachedHistory[idx - 1].equity : nil
        case .initialValue:
            reference = idx > 0 ? cachedHistory.first?.equity : nil
        case .principal:
            let principal = asset.principal - liabilities.reduce(0.0) { $0 + $1.principal }
            reference = principal == 0 ? nil : principal
        case .lastMonth:
            let refDate = Calendar.current.date(byAdding: .month, value: -1, to: entry.date)!
            reference = cachedHistory.last(where: { $0.date <= refDate })?.equity
        case .lastQuarter:
            let refDate = Calendar.current.date(byAdding: .month, value: -3, to: entry.date)!
            reference = cachedHistory.last(where: { $0.date <= refDate })?.equity
        case .ytd:
            let startOfYear = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: entry.date))!
            reference = cachedHistory.last(where: { $0.date <= startOfYear })?.equity
        case .lastYear:
            let refDate = Calendar.current.date(byAdding: .year, value: -1, to: entry.date)!
            reference = cachedHistory.last(where: { $0.date <= refDate })?.equity
        case .customDate:
            reference = cachedHistory.last(where: { $0.date <= customComparisonDate })?.equity
        }

        guard let reference else { return nil }
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        return (label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%)", positive: diff >= 0)
    }

    @ViewBuilder
    private var equityChart: some View {
        if showBenchmark {
            if benchmarkLoading {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Loading benchmark data…").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).frame(height: 220)
            } else if benchmarkDataMap.isEmpty, let error = benchmarkError {
                VStack(spacing: 8) {
                    Image(systemName: "wifi.exclamationmark").font(.title2).foregroundStyle(.secondary)
                    Text(error).font(.caption).foregroundStyle(.secondary)
                    Button("Retry") { loadBenchmarkData() }.font(.caption)
                }
                .frame(maxWidth: .infinity).frame(height: 220)
            } else {
                // Legend
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Circle().fill(equityTrendColor).frame(width: 8, height: 8)
                            Text("Equity").font(.caption2)
                        }
                        ForEach(selectedBenchmarks.sorted { $0.rawValue < $1.rawValue }) { benchmark in
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 1).fill(benchmarkColor(for: benchmark)).frame(width: 12, height: 3)
                                Text(benchmark.displayName).font(.caption2)
                            }
                        }
                    }
                }

                Text(benchmarkLegendText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Chart {
                    ForEach(filteredEquityHistory, id: \.date) { entry in
                        LineMark(
                            x: .value("Date", entry.date),
                            y: .value("Value", entry.equity),
                            series: .value("Series", "Equity")
                        )
                        .foregroundStyle(equityTrendColor)
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2))

                        PointMark(x: .value("Date", entry.date), y: .value("Value", entry.equity))
                            .foregroundStyle(equityTrendColor)
                            .symbolSize(20)
                    }

                    ForEach(selectedBenchmarks.sorted { $0.rawValue < $1.rawValue }) { benchmark in
                        if let data = benchmarkDataMap[benchmark] {
                            ForEach(data, id: \.date) { entry in
                                LineMark(
                                    x: .value("Date", entry.date),
                                    y: .value("Value", entry.value),
                                    series: .value("Series", benchmark.rawValue)
                                )
                                .foregroundStyle(benchmarkColor(for: benchmark))
                                .interpolationMethod(.catmullRom)
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 3]))
                            }
                        }
                    }
                }
                .chartYAxis { AxisMarks(position: .leading) { v in AxisValueLabel { if let d = v.as(Double.self) { Text(d.abbreviated).font(.caption2) } }; AxisGridLine() } }
                .chartXAxis { AxisMarks { v in AxisValueLabel { if let d = v.as(Date.self) { Text(d.formatted(.dateTime.month(.abbreviated).year(.twoDigits))).font(.caption2) } }; AxisGridLine() } }
                .chartYScale(domain: comparisonMin...comparisonMax)
                .frame(height: 220)
                .padding(.vertical, 8)
            }
        } else {
            Chart(filteredEquityHistory, id: \.date) { entry in
                LineMark(x: .value("Date", entry.date), y: .value("Equity", entry.equity)).foregroundStyle(equityTrendColor).interpolationMethod(.catmullRom)
                AreaMark(x: .value("Date", entry.date), yStart: .value("Min", minEquity), yEnd: .value("Equity", entry.equity))
                    .foregroundStyle(LinearGradient(colors: [equityTrendColor.opacity(0.25), equityTrendColor.opacity(0.01)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.catmullRom)
                PointMark(x: .value("Date", entry.date), y: .value("Equity", entry.equity)).foregroundStyle(equityTrendColor).symbolSize(30)
                if let sel = selectedEquityEntry, sel.date == entry.date {
                    RuleMark(x: .value("Date", entry.date)).foregroundStyle(Color.secondary.opacity(0.35)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
                                Text(entry.equity.formatted(.currency(code: "USD"))).font(.caption.weight(.semibold))
                            }.padding(8).background(Color(.systemBackground)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2), lineWidth: 1)).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) { v in AxisValueLabel { if let d = v.as(Double.self) { Text(d.abbreviated).font(.caption2) } }; AxisGridLine() } }
            .chartXAxis { AxisMarks { v in AxisValueLabel { if let d = v.as(Date.self) { Text(d.formatted(.dateTime.month(.abbreviated).year(.twoDigits))).font(.caption2) } }; AxisGridLine() } }
            .chartYScale(domain: minEquity...maxEquity)
            .frame(height: 220).padding(.vertical, 8)
            .chartOverlay { proxy in GeometryReader { geo in Rectangle().fill(Color.clear).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { v in guard let pf = proxy.plotFrame else { return }; let f = geo[pf]; let x = v.location.x - f.origin.x; guard x >= 0, x <= proxy.plotSize.width, let d: Date = proxy.value(atX: x) else { return }; selectedChartDate = d }.onEnded { _ in selectedChartDate = nil }) } }
        }
    }
}
