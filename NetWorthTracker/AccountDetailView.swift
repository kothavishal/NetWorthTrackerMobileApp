import SwiftUI
import SwiftData
import Charts

struct AccountDetailView: View {
    let account: Account
    @EnvironmentObject var storeManager: StoreManager
    @Query private var allAccounts: [Account]
    @State private var showingEditSheet = false
    @State private var showingAddEntrySheet = false
    @State private var showingPaywall = false
    @State private var snapshotToEdit: BalanceSnapshot? = nil
    @State private var snapshotToDelete: BalanceSnapshot? = nil
    @State private var selectedChartDate: Date?
    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var customComparisonDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var timePeriod: ChartTimePeriod = .all
    @State private var selectedBenchmarks: Set<Benchmark> = []
    @State private var benchmarkDataMap: [Benchmark: [(date: Date, value: Double)]] = [:]
    @State private var benchmarkLoading = false
    @State private var benchmarkError: String? = nil
    @State private var selectedOwner: String? // nil for "All"

    init(account: Account, selectedOwner: String? = nil) {
        self.account = account
        self._selectedOwner = State(initialValue: selectedOwner)
    }

    private var ownerShare: Double {
        guard let owner = selectedOwner else { return 1.0 }
        return account.ownerShare(for: owner)
    }

    private var sortedSnapshots: [BalanceSnapshot] {
        account.sortedSnapshots
    }

    private var filteredSnapshots: [BalanceSnapshot] {
        timePeriod.filterSnapshots(sortedSnapshots)
    }

    /// Header change — reflects the chart's time period
    private var overallChange: (label: String, positive: Bool)? {
        guard let currentSnapshot = sortedSnapshots.last else { return nil }
        let current = currentSnapshot.balance

        let referenceBalance: Double?
        if timePeriod == .prev {
            guard sortedSnapshots.count >= 2 else { return nil }
            referenceBalance = sortedSnapshots[sortedSnapshots.count - 2].balance
        } else if let startDate = timePeriod.startDate {
            referenceBalance = sortedSnapshots.first(where: { $0.date >= startDate })?.balance
                ?? sortedSnapshots.last(where: { $0.date <= startDate })?.balance
        } else {
            referenceBalance = sortedSnapshots.first?.balance
        }

        guard let reference = referenceBalance, reference != current else { return nil }
        
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let isPositive = account.category.isAsset ? diff >= 0 : diff <= 0
        
        let displayDiffUnscaled = account.category.isAsset ? diff : -diff
        let displayDiff = displayDiffUnscaled * ownerShare

        let sign = displayDiff >= 0 ? "+" : ""
        let pctSign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(displayDiff.formatted(.currency(code: "USD"))) (\(pctSign)\(String(format: "%.1f", abs(pct)))%) · \(timePeriod.rawValue)",
            positive: isPositive
        )
    }

    /// True if the overall trend is positive (considering asset vs liability)
    private var trendIsPositive: Bool {
        guard filteredSnapshots.count >= 2 else { return true }
        let first = filteredSnapshots.first!.balance
        let last = filteredSnapshots.last!.balance
        let isDecreasing = last < first
        // For assets: increase = positive. For liabilities: decrease = positive
        return account.category.isAsset ? !isDecreasing : isDecreasing
    }

    private var chartColor: Color {
        trendIsPositive ? Color.green : Color.red
    }

    private var latestSnapshotDate: Date? {
        sortedSnapshots.last?.date
    }

    private var balanceRange: String? {
        guard let minBalance = sortedSnapshots.map(\.balance).min(),
              let maxBalance = sortedSnapshots.map(\.balance).max() else {
            return nil
        }

        let minShared = minBalance * ownerShare
        let maxShared = maxBalance * ownerShare

        if minShared == maxShared {
            return minShared.formatted(.currency(code: "USD"))
        }

        return "\(minShared.formatted(.currency(code: "USD"))) - \(maxShared.formatted(.currency(code: "USD")))"
    }

    /// All-time high balance across all snapshots
    private var allTimeHigh: Double? {
        sortedSnapshots.map { $0.balance }.max()
    }

    /// Date when ATH was reached
    private var allTimeHighDate: Date? {
        guard let ath = allTimeHigh else { return nil }
        return sortedSnapshots.first(where: { $0.balance == ath })?.date
    }

    /// For liabilities, we display balance as negative so paydown shows as upward trend
    private var displayBalances: [Double] {
        filteredSnapshots.map { (account.category.isAsset ? $0.balance : -$0.balance) * ownerShare }
    }

    private var minValue: Double {
        let lo = displayBalances.min() ?? 0
        let hi = displayBalances.max() ?? 0
        if lo == hi { return lo - 100 }
        return lo - (hi - lo) * 0.05
    }

    private var maxValue: Double {
        let lo = displayBalances.min() ?? 0
        let hi = displayBalances.max() ?? 0
        if lo == hi { return hi + 100 }
        return hi + (hi - lo) * 0.05
    }

    private var selectedSnapshot: BalanceSnapshot? {
        guard let selectedChartDate,
              let nearest = nearestDate(to: selectedChartDate, in: filteredSnapshots.map(\.date)) else { return nil }
        return filteredSnapshots.first(where: { $0.date == nearest })
    }

    private func clampComparisonPeriodForCategory() {
        if !account.category.showsPrincipalField, comparisonPeriod == .principal {
            comparisonPeriod = .previousEntry
        }
    }

    // MARK: - Body

    var body: some View {
        List {
            headerSection
            investmentSummarySection
            chartSection
            historySection
        }
        .onAppear { clampComparisonPeriodForCategory() }
        .onChange(of: account.id) { _, _ in clampComparisonPeriodForCategory() }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .listStyle(.plain)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    Button {
                        showingAddEntrySheet = true
                    } label: {
                        Label("Add Entry", systemImage: "plus")
                    }

                    Button("Edit") { showingEditSheet = true }
                }
            }
        }
        .sheet(isPresented: $showingEditSheet) {
            AccountFormView(account: account)
                .id(account.id)
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallView()
        }
        .sheet(isPresented: $showingAddEntrySheet) {
            let latest = allAccounts.flatMap { $0.snapshots }.map(\.date).max()
            NewSnapshotView(account: account, defaultDate: latest)
        }
        .sheet(item: $snapshotToEdit) { snapshot in
            SnapshotEditView(snapshot: snapshot)
                .id(snapshot.id)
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

    // MARK: - Sections

    @ViewBuilder
    private var headerSection: some View {
        Section {
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    Text(account.category.emoji)
                        .font(.system(size: 28))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name)
                            .font(.headline)
                        HStack(spacing: 6) {
                            Text(account.category.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if account.category == .property {
                                Text("·")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(account.resolvedPropertySubtype.rawValue)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !account.owner.isEmpty {
                                Text("·")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(account.ownerDisplay)
                                    .font(.caption)
                                    .foregroundStyle(account.isJoint ? .indigo : .secondary)
                            }
                        }
                    }
                    Spacer()
                }
                Text((account.balance * ownerShare).formatted(.currency(code: "USD")))
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(account.category.isAsset ? Color.green : Color.red)
                headerMetadata
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            
            ownerFilter
        }
    }

    @ViewBuilder
    private var investmentSummarySection: some View {
        if supportsContributionSummary, totalContributed > 0 {
            Section {
                VStack(spacing: 0) {
                    Divider()

                    VStack(spacing: 10) {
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

                        investmentRow(
                            swatch: AnyView(Circle().fill(chartColor).frame(width: 8, height: 8)),
                            label: balanceLabelForSummary,
                            invested: totalContributed,
                            currentValue: account.balance * ownerShare,
                            change: balanceGrowthVsContributed
                        )

                        if showBenchmark {
                            ForEach(selectedBenchmarks.sorted { $0.rawValue < $1.rawValue }) { benchmark in
                                let summary = contributionBenchmarkSummary(for: benchmark)
                                investmentRow(
                                    swatch: AnyView(
                                        RoundedRectangle(cornerRadius: 1.5)
                                            .fill(benchmarkColor(for: benchmark))
                                            .frame(width: 14, height: 3)
                                    ),
                                    label: benchmark.displayName,
                                    invested: totalContributed,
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
    }

    @ViewBuilder
    private var chartSection: some View {
        if sortedSnapshots.count >= 2 {
            Section(header: chartSectionHeader) {
                ChartTimePeriodPicker(selected: $timePeriod)

                if let change = overallChange {
                    Text(change.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(change.positive ? Color.green : Color.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                
                chartContent
            }
            .onChange(of: timePeriod) { _, _ in
                if showBenchmark { loadBenchmarkData() }
            }
        }
    }
    
    @ViewBuilder
    private var historySection: some View {
        Section(header: historySectionHeader) {
            if comparisonPeriod == .customDate {
                DatePicker("Compare from", selection: $customComparisonDate, displayedComponents: .date)
                    .font(.caption)
            }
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

    /// Starting balance for the visible period — used as the hypothetical investment amount
    private var startingBalance: Double {
        guard let first = filteredSnapshots.first else { return 0 }
        return (account.category.isAsset ? first.balance : -first.balance) * ownerShare
    }

    /// All benchmark dollar values flattened for Y axis range
    private var allBenchmarkDollarValues: [Double] {
        benchmarkDataMap.values.flatMap { $0.map(\.value) }
    }

    /// Combined min/max for the dollar-value Y axis (account balances + benchmark values)
    private var comparisonMin: Double {
        let accountVals = displayBalances
        let all = accountVals + allBenchmarkDollarValues
        let lo = all.min() ?? 0
        let hi = all.max() ?? 0
        if lo == hi { return lo - 100 }
        return lo - (hi - lo) * 0.05
    }

    private var comparisonMax: Double {
        let accountVals = displayBalances
        let all = accountVals + allBenchmarkDollarValues
        let lo = all.min() ?? 0
        let hi = all.max() ?? 0
        if lo == hi { return hi + 100 }
        return hi + (hi - lo) * 0.05
    }

    private func loadBenchmarkData() {
        guard let startDate = filteredSnapshots.first?.date,
              let endDate = filteredSnapshots.last?.date else { return }
        let benchmarks = selectedBenchmarks
        guard !benchmarks.isEmpty else {
            benchmarkDataMap = [:]
            return
        }

        // Use contribution-aware benchmark when this account has a contribution
        // stream (401k / 529 / HSA / stocks / crypto). Otherwise fall back to
        // the simple flat-investment model.
        let useContribModel = supportsContributionSummary && totalContributed > 0
        let initialAmount = useContribModel ? initialAccountBalance : startingBalance
        let contribs = useContribModel
            ? accountContributions.filter { $0.date >= startDate && $0.date <= endDate && $0.amount > 0 }
            : []

        guard initialAmount + contribs.reduce(0, { $0 + $1.amount }) > 0 else {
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
                    if useContribModel {
                        data = try await BenchmarkService.shared.growthValuesWithContributions(
                            for: benchmark,
                            initialAmount: initialAmount,
                            contributions: contribs,
                            from: startDate,
                            to: endDate
                        )
                    } else {
                        data = try await BenchmarkService.shared.growthValues(
                            for: benchmark,
                            startingAmount: initialAmount,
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

    /// Whether this account supports a "total contributed" summary above the chart.
    /// Applies to investment accounts: 401k, 529, HSA, stocks, crypto.
    private var supportsContributionSummary: Bool {
        switch account.category {
        case .retirement401k, .plan529, .hsa, .stocks, .crypto:
            return true
        default:
            return false
        }
    }

    /// Flow contributions for this account (not a linked liability).
    /// Uses the `contribution` field for retirement/education/HSA,
    /// and net `bought - sold` for stocks/crypto.
    private var accountContributions: [(date: Date, amount: Double)] {
        let sorted = account.sortedSnapshots
        let fields = account.category.flowFields
        var out: [(date: Date, amount: Double)] = []
        for s in sorted {
            if fields.showsContribution, s.contribution > 0 {
                out.append((date: s.date, amount: s.contribution * ownerShare))
            }
            if fields.showsBuySell {
                let net = s.bought - s.sold
                if net != 0 {
                    out.append((date: s.date, amount: net * ownerShare))
                }
            }
        }
        return out
    }

    /// Initial investment: first snapshot's balance (what you started with)
    private var initialAccountBalance: Double {
        (account.sortedSnapshots.first?.balance ?? 0) * ownerShare
    }

    /// Total contributed = initial balance + sum of contributions (or net buy/sell)
    private var totalContributed: Double {
        guard supportsContributionSummary else { return 0 }
        let contribsSum = accountContributions.reduce(0) { $0 + $1.amount }
        return initialAccountBalance + contribsSum
    }

    /// Current balance growth vs total contributed
    private var balanceGrowthVsContributed: (label: String, positive: Bool)? {
        guard totalContributed > 0 else { return nil }
        let diff = (account.balance * ownerShare) - totalContributed
        let pct = (diff / totalContributed) * 100
        let sign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%)",
            positive: diff >= 0
        )
    }

    /// Short label for the account's balance row in the summary card.
    /// Uses the account's own name so the row reflects what was invested in.
    private var balanceLabelForSummary: String {
        account.name
    }

    /// Total-contributed-relative benchmark summary
    private func contributionBenchmarkSummary(for benchmark: Benchmark) -> (current: Double, label: String, positive: Bool)? {
        guard let data = benchmarkDataMap[benchmark],
              let last = data.last,
              totalContributed > 0 else { return nil }
        let diff = last.value - totalContributed
        let pct = (diff / totalContributed) * 100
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
    
    // MARK: - View Helpers

    @ViewBuilder
    private var ownerFilter: some View {
        if account.isJoint {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chipButton(title: "All", isSelected: selectedOwner == nil) {
                        selectedOwner = nil
                    }
                    ForEach(account.owners, id: \.self) { owner in
                        chipButton(title: owner, isSelected: selectedOwner == owner) {
                            selectedOwner = owner
                        }
                    }
                }
                .padding(.horizontal)
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
            .listRowSeparator(.hidden)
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

    @ViewBuilder
    private var headerMetadata: some View {
        VStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    metadataBadge(title: "Entries", value: "\(sortedSnapshots.count)")
                    if account.category.showsPrincipalField {
                        metadataBadge(
                            title: account.category.principalLabel,
                            value: (account.principal * ownerShare).formatted(.currency(code: "USD"))
                        )
                    }
                    if let ath = allTimeHigh {
                        metadataBadge(
                            title: "ATH",
                            value: (ath * ownerShare).formatted(.currency(code: "USD")),
                            highlight: true
                        )
                    }
                    if let athDate = allTimeHighDate {
                        metadataBadge(
                            title: "ATH Date",
                            value: athDate.formatted(date: .abbreviated, time: .omitted)
                        )
                    }
                }
            }
            // Updated as simple text below boxes
            if let latestSnapshotDate {
                Text("Updated \(latestSnapshotDate.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 2)
    }

    private func metadataBadge(title: String, value: String, highlight: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(highlight ? Color.orange : Color.secondary)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(highlight ? Color.orange : Color.primary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(highlight ? Color.orange.opacity(0.1) : Color(.secondarySystemBackground))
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
                flowDetails(for: snapshot)
            }
            Spacer()
            Text((snapshot.balance * ownerShare).formatted(.currency(code: "USD")))
                .font(.subheadline)
                .fontWeight(.medium)
        }
    }

    @ViewBuilder
    private func flowDetails(for snapshot: BalanceSnapshot) -> some View {
        let hasFlow = snapshot.contribution > 0 || snapshot.payment > 0 || snapshot.extraPrincipal > 0 || snapshot.propertyTax > 0 || snapshot.otherCosts > 0 || snapshot.rentReceived > 0 || snapshot.bought > 0 || snapshot.sold > 0
        if hasFlow {
            HStack(spacing: 8) {
                if snapshot.contribution > 0 {
                    let value = snapshot.contribution * ownerShare
                    Label("\(value.abbreviated)", systemImage: "plus.circle")
                        .font(.caption2)
                        .foregroundStyle(.indigo)
                }
                if snapshot.payment > 0 {
                    let value = snapshot.payment * ownerShare
                    Label("\(value.abbreviated)", systemImage: "minus.circle")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if snapshot.extraPrincipal > 0 {
                    let value = snapshot.extraPrincipal * ownerShare
                    Label("\(value.abbreviated)", systemImage: "plus.forwardslash.minus")
                        .font(.caption2)
                        .foregroundStyle(.teal)
                }
                if snapshot.propertyTax > 0 {
                    let value = snapshot.propertyTax * ownerShare
                    Label("\(value.abbreviated)", systemImage: "building.columns")
                        .font(.caption2)
                        .foregroundStyle(.brown)
                }
                if snapshot.otherCosts > 0 {
                    let value = snapshot.otherCosts * ownerShare
                    Label("\(value.abbreviated)", systemImage: "wrench.and.screwdriver")
                        .font(.caption2)
                        .foregroundStyle(.pink)
                }
                if snapshot.rentReceived > 0 {
                    let value = snapshot.rentReceived * ownerShare
                    Label("\(value.abbreviated)", systemImage: "dollarsign.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
                if snapshot.bought > 0 {
                    let value = snapshot.bought * ownerShare
                    Label("\(value.abbreviated)", systemImage: "cart.badge.plus")
                        .font(.caption2)
                        .foregroundStyle(.blue)
                }
                if snapshot.sold > 0 {
                    let value = snapshot.sold * ownerShare
                    Label("\(value.abbreviated)", systemImage: "cart.badge.minus")
                        .font(.caption2)
                        .foregroundStyle(.purple)
                }
            }
        }
    }

    private func changeVsPrevious(snapshot: BalanceSnapshot) -> (label: String, positive: Bool)? {
        if comparisonPeriod == .principal {
            guard account.category.showsPrincipalField, account.principal != 0 else { return nil }
            return comparisonPeriod.changeLabel(
                current: snapshot.balance * ownerShare,
                reference: account.principal * ownerShare,
                isLiability: !account.category.isAsset
            )
        }

        guard let ref = comparisonPeriod.referenceBalance(for: snapshot, in: sortedSnapshots, customDate: customComparisonDate) else { return nil }
        return comparisonPeriod.changeLabel(
            current: snapshot.balance * ownerShare, 
            reference: ref * ownerShare, 
            isLiability: !account.category.isAsset
        )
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

    // MARK: - Chart Content
    
    @ViewBuilder
    private var chartContent: some View {
        if showBenchmark {
            benchmarkChartContent
        } else {
            balanceChartContent
        }
    }

    @ViewBuilder
    private var balanceChartContent: some View {
        Chart(filteredSnapshots, id: \.id) { snapshot in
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

    @ViewBuilder
    private var benchmarkChartContent: some View {
        if benchmarkLoading {
            HStack {
                ProgressView()
                    .controlSize(.small)
                Text("Loading benchmark data…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 200)
        } else if benchmarkDataMap.isEmpty, let error = benchmarkError {
            VStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Retry") { loadBenchmarkData() }
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 200)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Circle().fill(chartColor).frame(width: 8, height: 8)
                        Text(account.name).font(.caption2)
                    }
                    ForEach(selectedBenchmarks.sorted { $0.rawValue < $1.rawValue }) { benchmark in
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(benchmarkColor(for: benchmark))
                                .frame(width: 12, height: 3)
                            Text(benchmark.displayName).font(.caption2)
                        }
                    }
                }
            }

            Chart {
                ForEach(filteredSnapshots, id: \.id) { snapshot in
                    LineMark(
                        x: .value("Date", snapshot.date),
                        y: .value("Value", displayValue(snapshot)),
                        series: .value("Series", "Account")
                    )
                    .foregroundStyle(chartColor)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2))

                    PointMark(
                        x: .value("Date", snapshot.date),
                        y: .value("Value", displayValue(snapshot))
                    )
                    .foregroundStyle(chartColor)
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
            .chartYAxis { yAxis }
            .chartXAxis { xAxis }
            .chartYScale(domain: comparisonMin...comparisonMax)
            .frame(height: 200)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Chart Marks

    private func displayValue(_ snapshot: BalanceSnapshot) -> Double {
        (account.category.isAsset ? snapshot.balance : -snapshot.balance) * ownerShare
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
                        Text((snapshot.balance * ownerShare).formatted(.currency(code: "USD")))
                            .font(.caption.weight(.semibold))
                    }
                    .padding(8)
                    .background(Color(.systemBackground))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
        }
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .leading) { value in
            AxisValueLabel {
                if let v = value.as(Double.self) {
                    Text(v.abbreviated)
                        .font(.caption2)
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
    
    // MARK: - Section Headers
    
    private var chartSectionHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(showBenchmark ? "Growth Comparison" : "Balance Over Time")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                if account.category.supportsBenchmark {
                    benchmarkMenu
                }
            }
            if showBenchmark {
                Text("If you invested \(startingBalance.formatted(.currency(code: "USD"))) in each")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !account.category.isAsset {
                Text("Upward trend = paydown progress")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
    
    private var benchmarkMenu: some View {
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
    }

    private var historySectionHeader: some View {
        HStack {
            Text("Balance History")
            Spacer()
            Menu {
                ForEach(account.category.comparisonPeriodsForAccountHistory, id: \.self) { period in
                    Button {
                        if !storeManager.isPremium && !period.isFree {
                            showingPaywall = true
                        } else {
                            comparisonPeriod = period
                        }
                    } label: {
                        HStack {
                            Text(period.rawValue)
                            if period == comparisonPeriod {
                                Image(systemName: "checkmark")
                            } else if !storeManager.isPremium && !period.isFree {
                                Image(systemName: "lock.fill")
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
        }
    }
}

// MARK: - New Snapshot View

struct NewSnapshotView: View {
    @Environment(\.dismiss) private var dismiss
    let account: Account
    var defaultDate: Date?

    @State private var balanceText: String = ""
    @State private var contributionText: String = ""
    @State private var paymentText: String = ""
    @State private var extraPrincipalText: String = ""
    @State private var propertyTaxText: String = ""
    @State private var otherCostsText: String = ""
    @State private var rentReceivedText: String = ""
    @State private var boughtText: String = ""
    @State private var soldText: String = ""
    @State private var date: Date

    init(account: Account, defaultDate: Date? = nil) {
        self.account = account
        self.defaultDate = defaultDate
        self._date = State(initialValue: defaultDate ?? Date())
    }

    private var isValid: Bool {
        Double(balanceText) != nil
    }

    private var flowFields: AccountCategory.FlowFields {
        account.category.flowFields
    }

    private var paymentFooterText: String {
        account.category.paymentFooter
    }

    private var paymentLabelText: String {
        account.category.paymentLabel + " $"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("New Entry") {
                    HStack {
                        Text("$*")
                        TextField("Balance", text: $balanceText)
                            .keyboardType(.decimalPad)
                    }
                    DatePicker("Date*", selection: $date, displayedComponents: .date)
                }

                if flowFields.showsContribution {
                    Section(header: Text("Contribution"), footer: Text("How much you contributed since the last entry. Helps distinguish growth from new money.")) {
                        HStack {
                            Text("$")
                            TextField("0", text: $contributionText)
                                .keyboardType(.decimalPad)
                        }
                    }
                }

                if flowFields.showsPayment {
                    Section(header: Text("Payment"), footer: Text(paymentFooterText)) {
                        HStack {
                            Text(paymentLabelText)
                            TextField("0", text: $paymentText)
                                .keyboardType(.decimalPad)
                        }
                        if account.category.showsExtraPrincipalField {
                            HStack {
                                Text("Extra principal $")
                                TextField("0", text: $extraPrincipalText)
                                    .keyboardType(.decimalPad)
                            }
                        }
                    }
                }

                if flowFields.showsPropertyTax {
                    Section(header: Text("Property Tax"), footer: Text("Property tax paid since the last entry. Included in S&P 500 comparison as money you could have invested instead.")) {
                        HStack {
                            Text("$")
                            TextField("0", text: $propertyTaxText)
                                .keyboardType(.decimalPad)
                        }
                    }

                    Section(header: Text("Other Costs"), footer: Text("Insurance, HOA, maintenance, repairs — anything beyond mortgage and taxes. Rolled into the rent-vs-buy comparison.")) {
                        HStack {
                            Text("$")
                            TextField("0", text: $otherCostsText)
                                .keyboardType(.decimalPad)
                        }
                    }

                    if account.collectsRentReceived {
                        Section(header: Text("Rent Received"), footer: Text("Rental income collected since the last entry. Offsets your home costs in the rent-vs-buy comparison.")) {
                            HStack {
                                Text("$")
                                TextField("0", text: $rentReceivedText)
                                    .keyboardType(.decimalPad)
                            }
                        }
                    }
                }

                if flowFields.showsBuySell {
                    Section(header: Text("Transactions"), footer: Text("Net amount you bought or sold since the last entry.")) {
                        HStack {
                            Text("Bought $")
                            TextField("0", text: $boughtText)
                                .keyboardType(.decimalPad)
                        }
                        HStack {
                            Text("Sold $")
                            TextField("0", text: $soldText)
                                .keyboardType(.decimalPad)
                        }
                    }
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
                balanceText = ""
            }
        }
    }

    private func save() {
        guard let balance = Double(balanceText) else { return }
        let contribution = Double(contributionText) ?? 0
        let payment = Double(paymentText) ?? 0
        let extraPrincipal = Double(extraPrincipalText) ?? 0
        let propertyTax = Double(propertyTaxText) ?? 0
        let otherCosts = Double(otherCostsText) ?? 0
        let rentReceived = Double(rentReceivedText) ?? 0
        let bought = Double(boughtText) ?? 0
        let sold = Double(soldText) ?? 0
        account.addSnapshot(
            balance: balance,
            date: date,
            contribution: contribution,
            payment: payment,
            extraPrincipal: extraPrincipal,
            propertyTax: propertyTax,
            otherCosts: otherCosts,
            rentReceived: rentReceived,
            bought: bought,
            sold: sold
        )
    }
}

// MARK: - Snapshot Edit View

struct SnapshotEditView: View {
    @Environment(\.dismiss) private var dismiss
    let snapshot: BalanceSnapshot

    @State private var balanceText: String = ""
    @State private var contributionText: String = ""
    @State private var paymentText: String = ""
    @State private var extraPrincipalText: String = ""
    @State private var propertyTaxText: String = ""
    @State private var otherCostsText: String = ""
    @State private var rentReceivedText: String = ""
    @State private var boughtText: String = ""
    @State private var soldText: String = ""
    @State private var date: Date = Date()

    private var isValid: Bool {
        Double(balanceText) != nil
    }

    private var flowFields: AccountCategory.FlowFields {
        snapshot.account?.category.flowFields ?? AccountCategory.FlowFields()
    }

    private var paymentFieldLabel: String {
        (snapshot.account?.category.paymentLabel ?? "Monthly payment") + " $"
    }

    private var showsExtraPrincipalField: Bool {
        snapshot.account?.category.showsExtraPrincipalField ?? true
    }

    private var showsRentReceivedField: Bool {
        snapshot.account?.collectsRentReceived ?? false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Edit Entry") {
                    HStack {
                        Text("$")
                        TextField("Balance", text: $balanceText)
                            .keyboardType(.decimalPad)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }

                if flowFields.showsContribution {
                    Section("Contribution") {
                        HStack {
                            Text("$")
                            TextField("0", text: $contributionText)
                                .keyboardType(.decimalPad)
                        }
                    }
                }

                if flowFields.showsPayment {
                    Section("Payment") {
                        HStack {
                            Text(paymentFieldLabel)
                            TextField("0", text: $paymentText)
                                .keyboardType(.decimalPad)
                        }
                        if showsExtraPrincipalField {
                            HStack {
                                Text("Extra principal $")
                                TextField("0", text: $extraPrincipalText)
                                    .keyboardType(.decimalPad)
                            }
                        }
                    }
                }

                if flowFields.showsPropertyTax {
                    Section("Property Tax") {
                        HStack {
                            Text("$")
                            TextField("0", text: $propertyTaxText)
                                .keyboardType(.decimalPad)
                        }
                    }

                    Section("Other Costs") {
                        HStack {
                            Text("$")
                            TextField("0", text: $otherCostsText)
                                .keyboardType(.decimalPad)
                        }
                    }

                    if showsRentReceivedField {
                        Section("Rent Received") {
                            HStack {
                                Text("$")
                                TextField("0", text: $rentReceivedText)
                                    .keyboardType(.decimalPad)
                            }
                        }
                    }
                }

                if flowFields.showsBuySell {
                    Section("Transactions") {
                        HStack {
                            Text("Bought $")
                            TextField("0", text: $boughtText)
                                .keyboardType(.decimalPad)
                        }
                        HStack {
                            Text("Sold $")
                            TextField("0", text: $soldText)
                                .keyboardType(.decimalPad)
                        }
                    }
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
                contributionText = snapshot.contribution == 0 ? "" : String(snapshot.contribution)
                paymentText = snapshot.payment == 0 ? "" : String(snapshot.payment)
                extraPrincipalText = snapshot.extraPrincipal == 0 ? "" : String(snapshot.extraPrincipal)
                propertyTaxText = snapshot.propertyTax == 0 ? "" : String(snapshot.propertyTax)
                otherCostsText = snapshot.otherCosts == 0 ? "" : String(snapshot.otherCosts)
                rentReceivedText = snapshot.rentReceived == 0 ? "" : String(snapshot.rentReceived)
                boughtText = snapshot.bought == 0 ? "" : String(snapshot.bought)
                soldText = snapshot.sold == 0 ? "" : String(snapshot.sold)
                date = snapshot.date
            }
        }
    }

    private func save() {
        guard let balance = Double(balanceText) else { return }
        snapshot.balance = balance
        snapshot.contribution = Double(contributionText) ?? 0
        snapshot.payment = Double(paymentText) ?? 0
        snapshot.extraPrincipal = Double(extraPrincipalText) ?? 0
        snapshot.propertyTax = Double(propertyTaxText) ?? 0
        snapshot.otherCosts = Double(otherCostsText) ?? 0
        snapshot.rentReceived = Double(rentReceivedText) ?? 0
        snapshot.bought = Double(boughtText) ?? 0
        snapshot.sold = Double(soldText) ?? 0
        snapshot.date = date
    }
}

