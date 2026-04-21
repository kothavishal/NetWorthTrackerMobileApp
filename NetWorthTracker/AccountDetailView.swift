import SwiftUI
import Charts

struct AccountDetailView: View {
    let account: Account
    @State private var showingEditSheet = false
    @State private var showingAddEntrySheet = false
    @State private var snapshotToEdit: BalanceSnapshot? = nil
    @State private var snapshotToDelete: BalanceSnapshot? = nil
    @State private var selectedChartDate: Date?
    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry

    private var sortedSnapshots: [BalanceSnapshot] {
        account.sortedSnapshots
    }

    private var overallChange: (label: String, positive: Bool)? {
        guard sortedSnapshots.count >= 2 else { return nil }
        let first = sortedSnapshots.first!.balance
        let last = sortedSnapshots.last!.balance
        let diff = last - first
        let pct = first != 0 ? (diff / first) * 100 : 0
        // For liabilities, a decrease in balance is positive (paydown progress)
        let isPositive = account.category.isAsset ? diff >= 0 : diff <= 0
        let displayDiff = account.category.isAsset ? diff : -diff
        let sign = displayDiff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(displayDiff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(pct)))%)",
            positive: isPositive
        )
    }

    private var chartColor: Color {
        account.category.isAsset ? Color.indigo : Color.red
    }

    private var latestSnapshotDate: Date? {
        sortedSnapshots.last?.date
    }

    private var balanceRange: String? {
        guard let minBalance = sortedSnapshots.map(\.balance).min(),
              let maxBalance = sortedSnapshots.map(\.balance).max() else {
            return nil
        }

        if minBalance == maxBalance {
            return minBalance.formatted(.currency(code: "USD"))
        }

        return "\(minBalance.formatted(.currency(code: "USD"))) - \(maxBalance.formatted(.currency(code: "USD")))"
    }

    /// For liabilities, we display balance as negative so paydown shows as upward trend
    private var displayBalances: [Double] {
        sortedSnapshots.map { account.category.isAsset ? $0.balance : -$0.balance }
    }

    private var minValue: Double {
        let min = displayBalances.min() ?? 0
        let max = displayBalances.max() ?? 0
        if min == max { return min - 100 }
        return account.category.isAsset ? min * 0.95 : min * 1.05
    }

    private var maxValue: Double {
        let min = displayBalances.min() ?? 0
        let max = displayBalances.max() ?? 0
        if min == max { return max + 100 }
        return account.category.isAsset ? max * 1.05 : max * 0.95
    }

    private var selectedSnapshot: BalanceSnapshot? {
        guard let selectedChartDate,
              let nearest = nearestDate(to: selectedChartDate, in: sortedSnapshots.map(\.date)) else { return nil }
        return sortedSnapshots.first(where: { $0.date == nearest })
    }

    var body: some View {
        List {
            // Header
            Section {
                VStack(spacing: 6) {
                    Text(account.category.emoji)
                        .font(.system(size: 48))
                    Text(account.name)
                        .font(.title2)
                        .fontWeight(.bold)
                    Text(account.category.rawValue)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(account.balance.formatted(.currency(code: "USD")))
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(account.category.isAsset ? Color.green : Color.red)
                        .padding(.top, 4)
                    if let change = overallChange {
                        Text(change.label)
                            .font(.subheadline)
                            .foregroundStyle(change.positive ? Color.green : Color.red)
                    }
                    headerMetadata
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }

            // Chart
            if sortedSnapshots.count >= 2 {
                Section(header: VStack(alignment: .leading, spacing: 2) {
                    Text("Balance Over Time")
                    if !account.category.isAsset {
                        Text("Upward trend = paydown progress")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }) {
                    Chart(sortedSnapshots, id: \.id) { snapshot in
                        areaMark(for: snapshot)
                        lineMark(for: snapshot)
                        pointMark(for: snapshot)
                    }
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
                    .chartYAxis { yAxis }
                    .chartXAxis { xAxis }
                    .chartYScale(domain: minValue...maxValue)
                    .frame(height: 200)
                    .padding(.vertical, 8)
                }
            }

            // History with swipe to edit/delete
            Section(header: HStack {
                Text("Balance History")
                Spacer()
                Picker("Compare", selection: $comparisonPeriod) {
                    ForEach(ComparisonPeriod.accountComparisonCases, id: \.self) { period in
                        Text(period.rawValue).tag(period)
                    }
                }
                .pickerStyle(.menu)
            }) {
                if sortedSnapshots.isEmpty {
                    Text("No history yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedSnapshots.reversed(), id: \.id) { snapshot in
                        historyRow(for: snapshot)
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button {
                                    snapshotToEdit = snapshot
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(.indigo)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    snapshotToDelete = snapshot
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .navigationTitle(account.name)
        .listStyle(.plain)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddEntrySheet = true
                } label: {
                    Label("Add Entry", systemImage: "plus")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showingEditSheet = true }
            }
        }
        .sheet(isPresented: $showingEditSheet) {
            AccountFormView(account: account)
        }
        .sheet(isPresented: $showingAddEntrySheet) {
            NewSnapshotView(account: account)
        }
        .sheet(item: $snapshotToEdit) { snapshot in
            SnapshotEditView(snapshot: snapshot)
        }
        .alert("Delete Entry?", isPresented: deleteAlertIsPresented, presenting: snapshotToDelete) { snapshot in
            Button("Delete", role: .destructive) {
                delete(snapshot: snapshot)
            }
            Button("Cancel", role: .cancel) {
                snapshotToDelete = nil
            }
        } message: { snapshot in
            Text("This will remove the \(snapshot.date.formatted(date: .abbreviated, time: .omitted)) balance entry.")
        }
    }

    // MARK: - History Row

    @ViewBuilder
    private var headerMetadata: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                metadataBadge(title: "Entries", value: "\(sortedSnapshots.count)")
                metadataBadge(title: "Principal", value: account.principal.formatted(.currency(code: "USD")))
                if let latestSnapshotDate {
                    metadataBadge(
                        title: "Updated",
                        value: latestSnapshotDate.formatted(date: .abbreviated, time: .omitted)
                    )
                }
            }

            if let balanceRange {
                Text("Range: \(balanceRange)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    private func metadataBadge(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func historyRow(for snapshot: BalanceSnapshot) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.subheadline)
                if let change = changeVsPrevious(snapshot: snapshot) {
                    Text(change.label)
                        .font(.caption)
                        .foregroundStyle(change.positive ? Color.green : Color.red)
                }
            }
            Spacer()
            Text(snapshot.balance.formatted(.currency(code: "USD")))
                .font(.subheadline)
                .fontWeight(.medium)
        }
    }

    private func changeVsPrevious(snapshot: BalanceSnapshot) -> (label: String, positive: Bool)? {
        if comparisonPeriod == .principal {
            guard account.principal != 0 else { return nil }
            return comparisonPeriod.changeLabel(
                current: snapshot.balance,
                reference: account.principal,
                isLiability: !account.category.isAsset
            )
        }

        guard let ref = comparisonPeriod.referenceBalance(for: snapshot, in: sortedSnapshots) else { return nil }
        return comparisonPeriod.changeLabel(current: snapshot.balance, reference: ref, isLiability: !account.category.isAsset)
    }

    private var deleteAlertIsPresented: Binding<Bool> {
        Binding(
            get: { snapshotToDelete != nil },
            set: { if !$0 { snapshotToDelete = nil } }
        )
    }

    private func delete(snapshot: BalanceSnapshot) {
        account.snapshots.removeAll { $0.id == snapshot.id }
        snapshotToDelete = nil
    }

    // MARK: - Chart Marks

    private func displayValue(_ snapshot: BalanceSnapshot) -> Double {
        account.category.isAsset ? snapshot.balance : -snapshot.balance
    }

    @ChartContentBuilder
    private func lineMark(for snapshot: BalanceSnapshot) -> some ChartContent {
        LineMark(
            x: .value("Date", snapshot.date),
            y: .value("Balance", displayValue(snapshot))
        )
        .foregroundStyle(chartColor)
        .interpolationMethod(.catmullRom)
    }

    @ChartContentBuilder
    private func areaMark(for snapshot: BalanceSnapshot) -> some ChartContent {
        AreaMark(
            x: .value("Date", snapshot.date),
            yStart: .value("Min", minValue),
            yEnd: .value("Balance", displayValue(snapshot))
        )
        .foregroundStyle(
            LinearGradient(
                colors: [chartColor.opacity(0.12), chartColor.opacity(0.01)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .interpolationMethod(.catmullRom)
    }

    @ChartContentBuilder
    private func pointMark(for snapshot: BalanceSnapshot) -> some ChartContent {
        PointMark(
            x: .value("Date", snapshot.date),
            y: .value("Balance", displayValue(snapshot))
        )
        .foregroundStyle(chartColor)
        .symbolSize(30)

        if let selectedSnapshot, selectedSnapshot.id == snapshot.id {
            RuleMark(x: .value("Selected Date", snapshot.date))
                .foregroundStyle(Color.secondary.opacity(0.35))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(snapshot.balance.formatted(.currency(code: "USD")))
                            .font(.caption.weight(.semibold))
                    }
                    .padding(8)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
        }
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .leading) { value in
            AxisValueLabel {
                if let v = value.as(Double.self) {
                    Text(v.abbreviated).font(.caption2)
                }
            }
            AxisGridLine()
        }
    }

    private var chartSubtitle: String {
        account.category.isAsset ? "" : "Negative values = outstanding balance. Upward trend = paydown progress."
    }

    private var xAxis: some AxisContent {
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
}

// MARK: - New Snapshot View

struct NewSnapshotView: View {
    @Environment(\.dismiss) private var dismiss
    let account: Account

    @State private var balanceText: String = ""
    @State private var date: Date = Date()

    private var isValid: Bool {
        Double(balanceText) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("New Entry") {
                    HStack {
                        Text("$")
                        TextField("Balance", text: $balanceText)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
            }
            .navigationTitle("Add Entry")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear {
                balanceText = String(account.balance)
            }
        }
    }

    private func save() {
        guard let balance = Double(balanceText) else { return }
        account.addSnapshot(balance: balance, date: date)
    }
}

// MARK: - Snapshot Edit View

struct SnapshotEditView: View {
    @Environment(\.dismiss) private var dismiss
    let snapshot: BalanceSnapshot

    @State private var balanceText: String = ""
    @State private var date: Date = Date()

    private var isValid: Bool {
        Double(balanceText) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Edit Entry") {
                    HStack {
                        Text("$")
                        TextField("Balance", text: $balanceText)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
            }
            .navigationTitle("Edit Entry")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear {
                balanceText = String(snapshot.balance)
                date = snapshot.date
            }
        }
    }

    private func save() {
        guard let balance = Double(balanceText) else { return }
        snapshot.balance = balance
        snapshot.date = date
    }
}
