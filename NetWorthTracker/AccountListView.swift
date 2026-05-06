import SwiftUI
import Charts

enum AccountSortOption: String, CaseIterable {
    case name = "Name"
    case lastUpdated = "Last Update"
    case valueHighToLow = "Value (High to low)"
    case type = "Type"
    case changePercent = "Change %"
    case changeValue = "Change value"
}

struct AccountRow: View {
    let account: Account
    let changeSummary: (label: String, positive: Bool)?
    var displayedBalance: Double? = nil
    var displayedOwner: String? = nil

    var body: some View {
        HStack {
            AccountMiniTrendView(account: account)
            Text(account.category.emoji)
                .font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name)
                    .font(.body)
                HStack(spacing: 4) {
                    Text(account.category.rawValue)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !account.owner.isEmpty {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(displayedOwner ?? account.ownerDisplay)
                            .font(.caption)
                            .foregroundStyle(account.isJoint ? .indigo : .secondary)
                    }
                }
                if let changeSummary {
                    Text(changeSummary.label)
                        .font(.caption)
                        .foregroundStyle(changeSummary.positive ? Color.green : Color.red)
                }
            }
            Spacer()
            Text((displayedBalance ?? account.balance).formatted(.currency(code: "USD")))
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(account.category.isAsset ? Color.green : Color.red)
        }
    }
}

struct AccountMiniTrendView: View {
    let account: Account

    private struct TrendPoint: Identifiable {
        let id = UUID()
        let date: Date
        let value: Double
    }

    private var trendPoints: [TrendPoint] {
        account.sortedSnapshots.map { snapshot in
            TrendPoint(
                date: snapshot.date,
                value: account.category.isAsset ? snapshot.balance : -snapshot.balance
            )
        }
    }

    private var trendColor: Color {
        guard trendPoints.count >= 2 else { return .green }
        let first = trendPoints.first!.value
        let last = trendPoints.last!.value
        // value is already negated for liabilities, so upward = positive for both
        return last >= first ? .green : .red
    }

    private var minValue: Double {
        let values = trendPoints.map(\.value)
        let min = values.min() ?? 0
        let max = values.max() ?? 0
        return min == max ? min - 1 : min
    }

    private var maxValue: Double {
        let values = trendPoints.map(\.value)
        let min = values.min() ?? 0
        let max = values.max() ?? 0
        return min == max ? max + 1 : max
    }

    var body: some View {
        Group {
            if trendPoints.count >= 2 {
                Chart(trendPoints) { point in
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Value", point.value)
                    )
                    .foregroundStyle(trendColor)
                    .interpolationMethod(.catmullRom)
                    }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartLegend(.hidden)
                .chartPlotStyle { plot in
                    plot.background(.clear)
                }
                .chartYScale(domain: minValue...maxValue)
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(.secondarySystemBackground))
                    .overlay {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: 56, height: 32)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}
