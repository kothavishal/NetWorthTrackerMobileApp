import SwiftUI
import SwiftData
import Charts

struct InsightsView: View {
    @Query private var accounts: [Account]
    @State private var selectedTab: InsightTab = .assets
    @State private var selectedCategories: Set<AccountCategory> = []

    enum InsightTab: String, CaseIterable {
        case assets = "Assets"
        case liabilities = "Liabilities"
    }

    private var filteredAccounts: [Account] {
        accounts.filter { $0.category.isAsset == (selectedTab == .assets) }
    }

    private var categoriesWithHistory: [AccountCategory] {
        categoriesHavingHistory(from: filteredAccounts)
    }

    private var visibleCategories: [AccountCategory] {
        if selectedCategories.isEmpty {
            return categoriesWithHistory
        }

        return categoriesWithHistory.filter { selectedCategories.contains($0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {

                    Picker("View", selection: $selectedTab) {
                        ForEach(InsightTab.allCases, id: \.self) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    if filteredAccounts.isEmpty {
                        EmptyInsightsPrompt(tab: selectedTab.rawValue)
                    } else {
                        CategoryTotalsSection(accounts: filteredAccounts)

                        if !categoriesWithHistory.isEmpty {
                            CategoryFilterSection(
                                categories: categoriesWithHistory,
                                selectedCategories: $selectedCategories
                            )

                            if !visibleCategories.isEmpty {
                                AllCategoriesTrendChart(
                                    accounts: filteredAccounts,
                                    categories: visibleCategories
                                )
                            } else {
                                EmptyCategoryFilterPrompt()
                            }
                        }
                    }
                }
                .padding(.top)
            }
            .navigationTitle("Categories")
            .background(Color.white)
            .onChange(of: selectedTab) { _, _ in
                selectedCategories = []
            }
        }
    }

    private func categoriesHavingHistory(from accounts: [Account]) -> [AccountCategory] {
        let allCategories = Set(accounts.map { $0.category })
        return allCategories.filter { category in
            let categoryAccounts = accounts.filter { $0.category == category }
            let allDates = Set(categoryAccounts.flatMap { $0.snapshots.map {
                Calendar.current.startOfDay(for: $0.date)
            }})
            return allDates.count >= 2
        }.sorted { $0.rawValue < $1.rawValue }
    }
}

// MARK: - Category Filter

struct CategoryFilterSection: View {
    let categories: [AccountCategory]
    @Binding var selectedCategories: Set<AccountCategory>

    private var allSelected: Bool {
        selectedCategories.isEmpty || selectedCategories.count == categories.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Chart Categories")
                    .font(.headline)
                Spacer()
                Menu {
                    Button(allSelected ? "Showing All" : "Show All") {
                        selectedCategories = Set(categories)
                    }

                    ForEach(categories, id: \.self) { category in
                        Button {
                            toggle(category)
                        } label: {
                            Label(
                                "\(category.emoji) \(category.rawValue)",
                                systemImage: selectedCategories.contains(category) || allSelected ? "checkmark" : ""
                            )
                        }
                    }
                } label: {
                    Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
                }
            }
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(
                        title: "All",
                        isSelected: allSelected
                    ) {
                        selectedCategories = Set(categories)
                    }

                    ForEach(categories, id: \.self) { category in
                        filterChip(
                            title: "\(category.emoji) \(category.rawValue)",
                            isSelected: selectedCategories.contains(category) || allSelected
                        ) {
                            toggle(category)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func toggle(_ category: AccountCategory) {
        if allSelected {
            selectedCategories = Set(categories)
        }

        if selectedCategories.contains(category) {
            selectedCategories.remove(category)
        } else {
            selectedCategories.insert(category)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .fontWeight(.medium)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isSelected ? Color.indigo : Color(.secondarySystemBackground))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct EmptyCategoryFilterPrompt: View {
    var body: some View {
        ContentUnavailableView(
            "No Categories Selected",
            systemImage: "line.3.horizontal.decrease.circle",
            description: Text("Choose one or more categories to show the chart.")
        )
        .padding(.horizontal)
    }
}

// MARK: - All Categories Trend Chart

struct AllCategoriesTrendChart: View {
    let accounts: [Account]
    let categories: [AccountCategory]
    @State private var selectedDate: Date?

    /// Palette of distinct colors for each category line
    private let palette: [Color] = [
        .indigo, .orange, .green, .pink, .teal, .purple, .yellow, .cyan, .mint, .red
    ]

    private func color(for category: AccountCategory) -> Color {
        guard let idx = categories.firstIndex(of: category) else { return .gray }
        return palette[idx % palette.count]
    }

    /// History for a given category: sum of all accounts in that category per date
    private func history(for category: AccountCategory) -> [(date: Date, balance: Double)] {
        let categoryAccounts = accounts.filter { $0.category == category }
        let allDates = Set(categoryAccounts.flatMap { $0.snapshots.map {
            Calendar.current.startOfDay(for: $0.date)
        }}).sorted()

        return allDates.map { date in
            let total = categoryAccounts.reduce(0.0) { sum, account in
                let balance = account.sortedSnapshots
                    .filter { Calendar.current.startOfDay(for: $0.date) <= date }
                    .last?.balance ?? 0
                return sum + balance
            }
            return (date: date, balance: total)
        }
    }

    /// Flat data for Chart
    private struct ChartEntry: Identifiable {
        let id = UUID()
        let category: AccountCategory
        let date: Date
        let balance: Double
    }

    private var chartData: [ChartEntry] {
        categories.flatMap { category in
            history(for: category).map { entry in
                ChartEntry(category: category, date: entry.date, balance: entry.balance)
            }
        }
    }

    private var allBalances: [Double] { chartData.map { $0.balance } }
    private var minValue: Double { (allBalances.min() ?? 0) * 0.95 }
    private var maxValue: Double { (allBalances.max() ?? 0) * 1.05 }

    private var selectedEntries: [ChartEntry] {
        guard let selectedDate,
              let nearest = nearestDate(to: selectedDate, in: chartData.map(\.date)) else { return [] }
        return chartData.filter { $0.date == nearest }
            .sorted { $0.category.rawValue < $1.category.rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Trends by Category")
                .font(.headline)
                .padding(.horizontal)

            // Legend
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(color(for: category))
                            .frame(width: 10, height: 10)
                        Text("\(category.emoji) \(category.rawValue)")
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
            .padding(.horizontal)

            Chart {
                ForEach(chartData) { entry in
                    LineMark(
                        x: .value("Date", entry.date),
                        y: .value("Balance", entry.balance)
                    )
                    .foregroundStyle(by: .value("Category", entry.category.rawValue))
                    .interpolationMethod(.catmullRom)

                    PointMark(
                        x: .value("Date", entry.date),
                        y: .value("Balance", entry.balance)
                    )
                    .foregroundStyle(by: .value("Category", entry.category.rawValue))
                    .symbolSize(25)
                }

                if let selectedDate,
                   let nearest = nearestDate(to: selectedDate, in: chartData.map(\.date)) {
                    RuleMark(x: .value("Selected Date", nearest))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(nearest.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                ForEach(selectedEntries) { entry in
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(color(for: entry.category))
                                            .frame(width: 6, height: 6)
                                        Text(entry.category.rawValue)
                                            .font(.caption2)
                                        Spacer()
                                        Text(entry.balance.formatted(.currency(code: "USD")))
                                            .font(.caption.weight(.semibold))
                                    }
                                }
                            }
                            .padding(8)
                            .frame(minWidth: 170)
                            .background(.thinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                }
            }
            .chartForegroundStyleScale(
                domain: categories.map { $0.rawValue },
                range: categories.map { color(for: $0) }
            )
            .chartLegend(.hidden) // we show our own legend above
            .chartYAxis {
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
            .chartYScale(domain: minValue...maxValue)
            .frame(height: 260)
            .padding()
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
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
                                    selectedDate = date
                                }
                                .onEnded { _ in
                                    selectedDate = nil
                                }
                        )
                }
            }
        }
    }
}

// MARK: - Category Totals Section

struct CategoryTotalsSection: View {
    let accounts: [Account]

    private var groupedByCategory: [(AccountCategory, Double)] {
        var dict: [AccountCategory: Double] = [:]
        for account in accounts {
            dict[account.category, default: 0] += account.balance
        }
        return dict.sorted { $0.value > $1.value }
    }

    private var grandTotal: Double {
        groupedByCategory.reduce(0) { $0 + $1.1 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Totals by Category")
                .font(.headline)
                .padding(.horizontal)

            VStack(spacing: 0) {
                ForEach(groupedByCategory, id: \.0) { category, total in
                    NavigationLink {
                        CategoryDetailView(
                            category: category,
                            accounts: accounts.filter { $0.category == category }
                        )
                    } label: {
                        HStack(spacing: 12) {
                            Text(category.emoji)
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(category.rawValue)
                                    .font(.subheadline)
                                Text("Tap for trend and history")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Color.gray.opacity(0.15))
                                            .frame(height: 6)
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(category.isAsset ? Color.indigo : Color.red)
                                            .frame(width: grandTotal > 0 ? geo.size.width * (total / grandTotal) : 0, height: 6)
                                    }
                                }
                                .frame(height: 6)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(total.formatted(.currency(code: "USD")))
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text(grandTotal > 0 ? "\(Int((total / grandTotal) * 100))%" : "0%")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 48)
                }

                HStack {
                    Text("Total")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Spacer()
                    Text(grandTotal.formatted(.currency(code: "USD")))
                        .font(.subheadline)
                        .fontWeight(.bold)
                }
                .padding()
                .background(Color.gray.opacity(0.05))
            }
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
        }
    }
}

// MARK: - Category Detail

struct CategoryDetailView: View {
    let category: AccountCategory
    let accounts: [Account]

    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var sortOption: AccountSortOption = .valueHighToLow

    private var categoryHistory: [(date: Date, balance: Double)] {
        let allDates = Set(accounts.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } }).sorted()

        return allDates.map { date in
            let total = accounts.reduce(0.0) { sum, account in
                let balance = account.sortedSnapshots
                    .filter { Calendar.current.startOfDay(for: $0.date) <= date }
                    .last?.balance ?? 0
                return sum + balance
            }
            return (date: date, balance: total)
        }
    }

    private var sortedAccounts: [Account] {
        accounts.sorted { lhs, rhs in
            switch sortOption {
            case .name:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .lastUpdated:
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .valueHighToLow:
                if lhs.balance != rhs.balance {
                    return lhs.balance > rhs.balance
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .type:
                if lhs.category.rawValue != rhs.category.rawValue {
                    return lhs.category.rawValue.localizedCaseInsensitiveCompare(rhs.category.rawValue) == .orderedAscending
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .changePercent:
                if sortMetric(for: lhs).percentValue != sortMetric(for: rhs).percentValue {
                    return sortMetric(for: lhs).percentValue > sortMetric(for: rhs).percentValue
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .changeValue:
                if sortMetric(for: lhs).changeValue != sortMetric(for: rhs).changeValue {
                    return sortMetric(for: lhs).changeValue > sortMetric(for: rhs).changeValue
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Text(category.emoji)
                        .font(.system(size: 44))
                    Text(category.rawValue)
                        .font(.title3.weight(.bold))
                    Text(accounts.reduce(0) { $0 + $1.balance }.formatted(.currency(code: "USD")))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(category.isAsset ? Color.green : Color.red)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            if categoryHistory.count >= 2 {
                Section("Trend") {
                    CategoryHistoryChart(category: category, history: categoryHistory)
                }
            }

            Section(header: historyHeader) {
                if categoryHistory.isEmpty {
                    Text("No history yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(categoryHistory.reversed(), id: \.date) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.subheadline)
                                if let change = categoryHistoryChange(for: entry) {
                                    Text(change.label)
                                        .font(.caption)
                                        .foregroundStyle(change.positive ? Color.green : Color.red)
                                }
                            }
                            Spacer()
                            Text(entry.balance.formatted(.currency(code: "USD")))
                                .font(.subheadline)
                                .fontWeight(.medium)
                        }
                    }
                }
            }

            Section("Accounts") {
                ForEach(sortedAccounts) { account in
                    NavigationLink(destination: AccountDetailView(account: account)) {
                        AccountRow(
                            account: account,
                            changeSummary: accountChangeSummary(for: account)
                        )
                    }
                }
            }
        }
        .navigationTitle(category.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .listStyle(.plain)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort by", selection: $sortOption) {
                        ForEach(AccountSortOption.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }

                Menu {
                    Picker("Compare from", selection: $comparisonPeriod) {
                        ForEach(ComparisonPeriod.accountComparisonCases, id: \.self) { period in
                            Text(period.rawValue).tag(period)
                        }
                    }
                } label: {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                }
            }
        }
    }

    private var historyHeader: some View {
        HStack {
            Text("Category History")
            Spacer()
            Text(comparisonPeriod.rawValue)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func categoryHistoryChange(for entry: (date: Date, balance: Double)) -> (label: String, positive: Bool)? {
        guard let idx = categoryHistory.firstIndex(where: { $0.date == entry.date }) else { return nil }

        let reference: Double?
        switch comparisonPeriod {
        case .principal:
            let totalPrincipal = accounts.reduce(0.0) { $0 + $1.principal }
            reference = totalPrincipal == 0 ? nil : totalPrincipal
        case .previousEntry:
            reference = idx > 0 ? categoryHistory[idx - 1].balance : nil
        case .initialValue:
            reference = idx > 0 ? categoryHistory.first?.balance : nil
        case .lastMonth:
            let refDate = Calendar.current.date(byAdding: .month, value: -1, to: entry.date)!
            reference = categoryHistory.last(where: { $0.date <= refDate })?.balance
        case .lastQuarter:
            let refDate = Calendar.current.date(byAdding: .month, value: -3, to: entry.date)!
            reference = categoryHistory.last(where: { $0.date <= refDate })?.balance
        case .ytd:
            let startOfYear = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: entry.date))!
            reference = categoryHistory.last(where: { $0.date <= startOfYear })?.balance
        case .lastYear:
            let refDate = Calendar.current.date(byAdding: .year, value: -1, to: entry.date)!
            reference = categoryHistory.last(where: { $0.date <= refDate })?.balance
        }

        guard let reference else { return nil }
        return comparisonPeriod.changeLabel(current: entry.balance, reference: reference, isLiability: !category.isAsset)
    }

    private func accountChangeSummary(for account: Account) -> (label: String, positive: Bool)? {
        guard let metric = accountChangeMetric(for: account) else { return nil }
        let sign = metric.changeValue >= 0 ? "+" : ""
        return (
            label: "\(sign)\(metric.changeValue.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(metric.percentValue)))%)",
            positive: metric.positive
        )
    }

    private func sortMetric(for account: Account) -> (changeValue: Double, percentValue: Double) {
        guard let metric = accountChangeMetric(for: account) else {
            return (changeValue: -.infinity, percentValue: -.infinity)
        }
        return (metric.changeValue, metric.percentValue)
    }

    private func accountChangeMetric(for account: Account) -> (changeValue: Double, percentValue: Double, positive: Bool)? {
        guard let currentSnapshot = account.sortedSnapshots.last else { return nil }

        let reference: Double?
        switch comparisonPeriod {
        case .principal:
            reference = account.principal == 0 ? nil : account.principal
        default:
            reference = comparisonPeriod.referenceBalance(for: currentSnapshot, in: account.sortedSnapshots)
        }

        guard let reference else { return nil }

        let rawDiff = currentSnapshot.balance - reference
        let displayDiff = category.isAsset ? rawDiff : -rawDiff
        let percentValue = reference != 0 ? abs((rawDiff / reference) * 100) : 0
        let positive = category.isAsset ? rawDiff >= 0 : rawDiff <= 0

        return (displayDiff, percentValue, positive)
    }
}

struct CategoryHistoryChart: View {
    let category: AccountCategory
    let history: [(date: Date, balance: Double)]
    @State private var selectedDate: Date?

    private var displayValues: [Double] {
        history.map { category.isAsset ? $0.balance : -$0.balance }
    }

    private var minValue: Double {
        let min = displayValues.min() ?? 0
        let max = displayValues.max() ?? 0
        return min == max ? min - 100 : min * 0.95
    }

    private var maxValue: Double {
        let min = displayValues.min() ?? 0
        let max = displayValues.max() ?? 0
        return min == max ? max + 100 : max * 1.05
    }

    private var selectedEntry: (date: Date, balance: Double)? {
        guard let selectedDate,
              let nearest = nearestDate(to: selectedDate, in: history.map(\.date)) else { return nil }
        return history.first(where: { $0.date == nearest })
    }

    var body: some View {
        Chart(history, id: \.date) { entry in
            LineMark(
                x: .value("Date", entry.date),
                y: .value("Balance", category.isAsset ? entry.balance : -entry.balance)
            )
            .foregroundStyle(category.isAsset ? Color.indigo : Color.red)
            .interpolationMethod(.catmullRom)

            AreaMark(
                x: .value("Date", entry.date),
                yStart: .value("Min", minValue),
                yEnd: .value("Balance", category.isAsset ? entry.balance : -entry.balance)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [
                        (category.isAsset ? Color.indigo : Color.red).opacity(0.25),
                        (category.isAsset ? Color.indigo : Color.red).opacity(0.02)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .interpolationMethod(.catmullRom)

            PointMark(
                x: .value("Date", entry.date),
                y: .value("Balance", category.isAsset ? entry.balance : -entry.balance)
            )
            .foregroundStyle(category.isAsset ? Color.indigo : Color.red)
            .symbolSize(30)

            if let selectedEntry, selectedEntry.date == entry.date {
                RuleMark(x: .value("Selected Date", entry.date))
                    .foregroundStyle(Color.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(entry.balance.formatted(.currency(code: "USD")))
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
                        Text(v.abbreviated)
                            .font(.caption2)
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
        .chartYScale(domain: minValue...maxValue)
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
                                selectedDate = date
                            }
                            .onEnded { _ in
                                selectedDate = nil
                            }
                    )
            }
        }
    }
}

// MARK: - Empty State

struct EmptyInsightsPrompt: View {
    let tab: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("No \(tab) yet")
                .font(.headline)
            Text("Add \(tab.lowercased()) in the Accounts tab to see insights.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(40)
    }
}
