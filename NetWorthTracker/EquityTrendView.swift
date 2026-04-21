import SwiftUI
import SwiftData
import Charts

struct EquityTrendView: View {
    @Query private var accounts: [Account]
    @State private var selectedAsset: Account? = nil
    @State private var selectedLiability: Account? = nil
    @State private var selectedChartDate: Date?

    private var assetAccounts: [Account] {
        accounts.filter { $0.category.isAsset }
    }

    private var liabilityAccounts: [Account] {
        accounts.filter { !$0.category.isAsset }
    }

    private var equityHistory: [(date: Date, equity: Double)] {
        guard let asset = selectedAsset, let liability = selectedLiability else { return [] }
        return asset.equityHistory(liability: liability)
    }

    private var currentEquity: Double {
        equityHistory.last?.equity ?? 0
    }

    private var equityChange: (label: String, positive: Bool)? {
        guard equityHistory.count >= 2 else { return nil }
        let first = equityHistory.first!.equity
        let last = equityHistory.last!.equity
        let diff = last - first
        let pct = first != 0 ? (diff / first) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%)",
            positive: diff >= 0
        )
    }

    private var minEquity: Double {
        let values = equityHistory.map { $0.equity }
        let min = values.min() ?? 0
        let max = values.max() ?? 0
        if min == max { return min - 100 }
        return min * (min >= 0 ? 0.95 : 1.05)
    }

    private var maxEquity: Double {
        let values = equityHistory.map { $0.equity }
        let min = values.min() ?? 0
        let max = values.max() ?? 0
        if min == max { return max + 100 }
        return max * (max >= 0 ? 1.05 : 0.95)
    }

    private var selectedEquityEntry: (date: Date, equity: Double)? {
        guard let selectedChartDate,
              let nearest = nearestDate(to: selectedChartDate, in: equityHistory.map(\.date)) else { return nil }
        return equityHistory.first(where: { $0.date == nearest })
    }

    var body: some View {
        NavigationStack {
            List {
                // Account selectors
                Section("Select Accounts") {
                    Picker("Asset", selection: $selectedAsset) {
                        Text("Select asset").tag(nil as Account?)
                        ForEach(assetAccounts) { account in
                            Text("\(account.category.emoji) \(account.name)").tag(account as Account?)
                        }
                    }

                    Picker("Liability", selection: $selectedLiability) {
                        Text("Select liability").tag(nil as Account?)
                        ForEach(liabilityAccounts) { account in
                            Text("\(account.category.emoji) \(account.name)").tag(account as Account?)
                        }
                    }
                }

                // Equity summary
                if selectedAsset != nil && selectedLiability != nil {
                    Section {
                        VStack(spacing: 8) {
                            Text("Current Equity")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(currentEquity.formatted(.currency(code: "USD")))
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .foregroundStyle(currentEquity >= 0 ? Color.green : Color.red)
                            if let change = equityChange {
                                Text(change.label)
                                    .font(.subheadline)
                                    .foregroundStyle(change.positive ? Color.green : Color.red)
                            }

                            // Asset vs Liability breakdown
                            HStack(spacing: 16) {
                                VStack(spacing: 4) {
                                    Text("Asset Value")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text((selectedAsset?.balance ?? 0).formatted(.currency(code: "USD")))
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundStyle(Color.green)
                                }
                                .frame(maxWidth: .infinity)

                                VStack(spacing: 4) {
                                    Text("Loan Balance")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text((selectedLiability?.balance ?? 0).formatted(.currency(code: "USD")))
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundStyle(Color.red)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }

                    // Equity trend chart
                    if equityHistory.count >= 2 {
                        Section(header: Text("Equity Trend")) {
                            Chart(equityHistory, id: \.date) { entry in
                                LineMark(
                                    x: .value("Date", entry.date),
                                    y: .value("Equity", entry.equity)
                                )
                                .foregroundStyle(Color.indigo)
                                .interpolationMethod(.catmullRom)

                                AreaMark(
                                    x: .value("Date", entry.date),
                                    yStart: .value("Min", minEquity),
                                    yEnd: .value("Equity", entry.equity)
                                )
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [Color.indigo.opacity(0.25), Color.indigo.opacity(0.01)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .interpolationMethod(.catmullRom)

                                PointMark(
                                    x: .value("Date", entry.date),
                                    y: .value("Equity", entry.equity)
                                )
                                .foregroundStyle(Color.indigo)
                                .symbolSize(30)

                                if let selectedEquityEntry, selectedEquityEntry.date == entry.date {
                                    RuleMark(x: .value("Selected Date", entry.date))
                                        .foregroundStyle(Color.secondary.opacity(0.35))
                                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                Text(entry.equity.formatted(.currency(code: "USD")))
                                                    .font(.caption.weight(.semibold))
                                            }
                                            .padding(8)
                                            .background(.thinMaterial)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                        }
                                }
                            }
                            .chartYAxis {
                                AxisMarks(position: .leading) { value in
                                    AxisValueLabel {
                                        if let v = value.as(Double.self) {
                                            Text(v.abbreviated).font(.caption2)
                                        }
                                    }
                                    AxisGridLine()
                                }
                            }
                            .chartXAxis {
                                AxisMarks { value in
                                    AxisValueLabel {
                                        if let d = value.as(Date.self) {
                                            Text(d.formatted(.dateTime.month(.abbreviated).year(.twoDigits)))
                                                .font(.caption2)
                                        }
                                    }
                                    AxisGridLine()
                                }
                            }
                            .chartYScale(domain: minEquity...maxEquity)
                            .frame(height: 220)
                            .padding(.vertical, 8)
                            .chartOverlay { proxy in
                                GeometryReader { geometry in
                                    Rectangle()
                                        .fill(Color.clear)
                                        .contentShape(Rectangle())
                                        .gesture(
                                            DragGesture(minimumDistance: 0)
                                                .onChanged { value in
                                                    guard let plotFrame = proxy.plotFrame else { return }
                                                    let frame = geometry[plotFrame]
                                                    let xPosition = value.location.x - frame.origin.x
                                                    guard xPosition >= 0,
                                                          xPosition <= proxy.plotSize.width,
                                                          let date: Date = proxy.value(atX: xPosition) else { return }
                                                    selectedChartDate = date
                                                }
                                                .onEnded { _ in
                                                    selectedChartDate = nil
                                                }
                                        )
                                }
                            }
                        }

                        // Equity history table
                        Section("Equity History") {
                            ForEach(equityHistory.reversed(), id: \.date) { entry in
                                HStack {
                                    Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(entry.equity.formatted(.currency(code: "USD")))
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundStyle(entry.equity >= 0 ? Color.green : Color.red)
                                }
                            }
                        }
                    } else {
                        Section {
                            Text("Add balance history to both accounts to see equity trend.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // Empty state
                if selectedAsset == nil || selectedLiability == nil {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "house.and.flag")
                                .font(.system(size: 48))
                                .foregroundStyle(.secondary)
                            Text("Select an asset and its linked liability above to see equity trend.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                }
            }
            .navigationTitle("Equity Trend")
        }
    }
}
