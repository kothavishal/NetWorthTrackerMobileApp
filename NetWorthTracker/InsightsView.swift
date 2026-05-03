import SwiftUI
import SwiftData
import Charts

struct InsightsView: View {
    @Query private var accounts: [Account]
    @State private var insightMode: InsightMode = .byCategory
    @State private var selectedTab: InsightTab = .assets
    @State private var selectedCategories: Set<AccountCategory> = []
    @State private var selectedOwners: Set<String> = []
    @State private var chartPage: Int = 0
    @State private var showingTotalHistory = false

    enum InsightMode: String, CaseIterable {
        case byCategory = "By Category"
        case byOwner = "By Owner"
    }

    enum InsightTab: String, CaseIterable {
        case assets = "Assets"
        case liabilities = "Liabilities"
        case equity = "Equity"
    }

    private var allOwners: [String] {
        Array(Set(accounts.flatMap { $0.owners })).sorted()
    }

    private var visibleOwners: [String] {
        if selectedOwners.isEmpty { return allOwners }
        return allOwners.filter { selectedOwners.contains($0) }
    }

    private var filteredAccounts: [Account] {
        accounts.filter { $0.category.isAsset == (selectedTab == .assets) }
    }

    /// Accounts filtered by both tab (asset/liability) and selected categories
    private var categoryFilteredAccounts: [Account] {
        if selectedCategories.isEmpty { return filteredAccounts }
        return filteredAccounts.filter { selectedCategories.contains($0.category) }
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
            if insightMode == .byCategory && selectedTab == .equity {
                // Equity uses List layout, shown directly
                VStack(spacing: 0) {
                    VStack(spacing: 8) {
                        Picker("Mode", selection: $insightMode) {
                            ForEach(InsightMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)

                        Picker("View", selection: $selectedTab) {
                            ForEach(InsightTab.allCases, id: \.self) { tab in
                                Text(tab.rawValue).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 4)

                    EquityTrendContentView()
                }
                .navigationTitle("Breakdown")
                .background(Color(.systemBackground))
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        Picker("Mode", selection: $insightMode) {
                            ForEach(InsightMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)

                        if insightMode == .byCategory {
                            categoryInsightsView
                        } else {
                            ownerInsightsView
                        }
                    }
                    .padding(.top, 4)
                }
                .navigationTitle("Breakdown")
                .background(Color(.systemBackground))
            }
        }
        .onChange(of: selectedTab) { _, _ in
            selectedCategories = []
            chartPage = 0
        }
        .onChange(of: insightMode) { _, _ in
            chartPage = 0
            selectedOwners = []
        }
    }

    // MARK: - Category Insights

    @ViewBuilder
    private var categoryInsightsView: some View {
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
            if !categoriesWithHistory.isEmpty {
                CategoryFilterSection(
                    categories: categoriesWithHistory,
                    selectedCategories: $selectedCategories
                )
            }

            // Total summary — tappable for history
            ZStack {
                NavigationLink {
                    TotalHistoryView(
                        title: "Total \(selectedTab.rawValue)",
                        accounts: categoryFilteredAccounts,
                        isAsset: selectedTab == .assets
                    )
                } label: {
                    EmptyView()
                }
                .opacity(0)

                HStack(spacing: 8) {
                    Image(systemName: selectedTab == .assets ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(selectedTab == .assets ? .green : .red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Total \(selectedTab.rawValue)")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(categoryFilteredAccounts.reduce(0) { $0 + $1.balance }.formatted(.currency(code: "USD")))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(selectedTab == .assets ? Color.green : Color.red)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 4)

            VStack(spacing: 4) {
                TabView(selection: $chartPage) {
                    CategoryPieChart(accounts: categoryFilteredAccounts, selectedCategories: selectedCategories)
                        .tag(0)

                    if !categoriesWithHistory.isEmpty && !visibleCategories.isEmpty {
                        AllCategoriesTrendChart(
                            accounts: categoryFilteredAccounts,
                            categories: visibleCategories
                        )
                        .tag(1)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 340)

                HStack(spacing: 16) {
                    Button { withAnimation { chartPage = 0 } } label: {
                        Text("Allocation")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(chartPage == 0 ? Color.indigo : Color.secondary)
                    }
                    if !categoriesWithHistory.isEmpty && !visibleCategories.isEmpty {
                        Button { withAnimation { chartPage = 1 } } label: {
                            Text("Trends")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(chartPage == 1 ? Color.indigo : Color.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.bottom, 4)
            }

            CategoryTotalsSection(accounts: categoryFilteredAccounts)
        }
    }

    // MARK: - Owner Insights

    @ViewBuilder
    private var ownerInsightsView: some View {
        if allOwners.isEmpty {
            ContentUnavailableView(
                "No Owners",
                systemImage: "person.2",
                description: Text("Add owner names to your accounts to see insights by owner.")
            )
        } else {
            // Owner filter chips
            OwnerFilterSection(owners: allOwners, selectedOwners: $selectedOwners)

            VStack(spacing: 4) {
                TabView(selection: $chartPage) {
                    OwnerPieChart(accounts: accounts, selectedOwners: selectedOwners)
                        .tag(0)

                    OwnerTrendChart(accounts: accounts, owners: visibleOwners)
                        .tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 340)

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
                .padding(.bottom, 4)
            }

            OwnerTotalsSection(accounts: accounts, owners: visibleOwners)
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

        // Pre-sort snapshots once per account
        let sortedByAccount = categoryAccounts.map { $0.sortedSnapshots }

        return allDates.map { date in
            let total = sortedByAccount.reduce(0.0) { sum, sorted in
                var lastBalance = 0.0
                for snapshot in sorted {
                    if Calendar.current.startOfDay(for: snapshot.date) <= date {
                        lastBalance = snapshot.balance
                    } else { break }
                }
                return sum + lastBalance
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
    private var minValue: Double {
        let lo = allBalances.min() ?? 0
        let hi = allBalances.max() ?? 0
        if lo == hi { return lo - 100 }
        return lo - (hi - lo) * 0.05
    }
    private var maxValue: Double {
        let lo = allBalances.min() ?? 0
        let hi = allBalances.max() ?? 0
        if lo == hi { return hi + 100 }
        return hi + (hi - lo) * 0.05
    }

    private var selectedEntries: [ChartEntry] {
        guard let selectedDate,
              let nearest = nearestDate(to: selectedDate, in: chartData.map(\.date)) else { return [] }
        return chartData.filter { $0.date == nearest }
            .sorted { $0.category.rawValue < $1.category.rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
                            .background(Color(.systemBackground))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2), lineWidth: 1))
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
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            LongPressGesture(minimumDuration: 0.2)
                                .sequenced(before: DragGesture(minimumDistance: 0))
                                .onChanged { value in
                                    switch value {
                                    case .second(true, let drag):
                                        guard let drag,
                                              let plotFrame = proxy.plotFrame else { return }
                                        let frame = geometry[plotFrame]
                                        let xPosition = drag.location.x - frame.origin.x
                                        guard xPosition >= 0,
                                              xPosition <= proxy.plotSize.width,
                                              let date: Date = proxy.value(atX: xPosition) else { return }
                                        selectedDate = date
                                    default: break
                                    }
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

// MARK: - Category Pie Chart

struct CategoryPieChart: View {
    let accounts: [Account]
    var selectedCategories: Set<AccountCategory> = []
    @State private var selectedCategory: AccountCategory? = nil

    private let palette: [Color] = [
        .indigo, .orange, .green, .pink, .teal, .purple, .yellow, .cyan, .mint, .red
    ]

    private var groupedByCategory: [(category: AccountCategory, total: Double)] {
        var dict: [AccountCategory: Double] = [:]
        for account in accounts {
            dict[account.category, default: 0] += account.balance
        }
        let all = dict.sorted { $0.value > $1.value }
            .map { (category: $0.key, total: $0.value) }
        // Filter if categories are selected
        if selectedCategories.isEmpty { return all }
        return all.filter { selectedCategories.contains($0.category) }
    }

    private var grandTotal: Double {
        groupedByCategory.reduce(0) { $0 + $1.total }
    }

    private func color(for index: Int) -> Color {
        palette[index % palette.count]
    }

    private var selectedEntry: (category: AccountCategory, total: Double, index: Int)? {
        guard let cat = selectedCategory,
              let idx = groupedByCategory.firstIndex(where: { $0.category == cat }) else { return nil }
        return (category: cat, total: groupedByCategory[idx].total, index: idx)
    }

    private func findCategory(by angleValue: Double) -> AccountCategory? {
        var cumulative = 0.0
        for entry in groupedByCategory {
            cumulative += entry.total
            if angleValue <= cumulative {
                return entry.category
            }
        }
        return groupedByCategory.last?.category
    }

    var body: some View {
        if !groupedByCategory.isEmpty {
            VStack(spacing: 8) {
                ZStack {
                    Chart(Array(groupedByCategory.enumerated()), id: \.element.category) { index, entry in
                        SectorMark(
                            angle: .value("Amount", entry.total),
                            innerRadius: .ratio(0.55),
                            outerRadius: selectedCategory == entry.category ? .ratio(1.0) : .ratio(0.92),
                            angularInset: 1.5
                        )
                        .foregroundStyle(color(for: index).opacity(selectedCategory == nil || selectedCategory == entry.category ? 1.0 : 0.4))
                        .cornerRadius(4)
                    }
                    .chartLegend(.hidden)
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartAngleSelection(value: $selectedAngle)
                    .onChange(of: selectedAngle) { _, newValue in
                        if let angle = newValue {
                            withAnimation(.easeInOut(duration: 0.15)) { selectedCategory = findCategory(by: angle) }
                        } else {
                            withAnimation(.easeInOut(duration: 0.15)) { selectedCategory = nil }
                        }
                    }
                    .onTapGesture {
                        // Tap on empty area clears selection
                        withAnimation { selectedCategory = nil; selectedAngle = nil }
                    }
                    .frame(height: 160)
                    .padding(.horizontal)

                    // Center label when selected
                    if let selected = selectedEntry {
                        VStack(spacing: 2) {
                            Text("\(selected.category.emoji) \(selected.category.rawValue)")
                                .font(.caption.weight(.semibold))
                            Text(selected.total.formatted(.currency(code: "USD")))
                                .font(.caption2.weight(.bold))
                            Text(grandTotal > 0 ? "\(Int((selected.total / grandTotal) * 100))%" : "")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .allowsHitTesting(false)
                    }
                }

                // Legend - compact 2-column grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                    ForEach(Array(groupedByCategory.enumerated()), id: \.element.category) { index, entry in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedCategory = entry.category
                            }
                            // Auto-clear after a moment
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                withAnimation { if selectedCategory == entry.category { selectedCategory = nil } }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(color(for: index))
                                    .frame(width: 8, height: 8)
                                Text("\(entry.category.emoji)\(entry.category.rawValue)")
                                    .font(.caption2)
                                    .lineLimit(1)
                                    .foregroundStyle(selectedCategory == nil || selectedCategory == entry.category ? .primary : .secondary)
                                Spacer()
                                Text("\(entry.total.abbreviated) · \(grandTotal > 0 ? "\(Int((entry.total / grandTotal) * 100))%" : "0%")")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .padding(.vertical, 4)
        }
    }

    @State private var selectedAngle: Double? = nil

    private func updateSelection() {
        if let angle = selectedAngle {
            selectedCategory = findCategory(by: angle)
        }
    }
}

extension CategoryPieChart {
    // onChange workaround for the angle binding
    var angleBinding: Binding<Double?> {
        Binding(
            get: { selectedAngle },
            set: { newValue in
                selectedAngle = newValue
                if let angle = newValue {
                    withAnimation { selectedCategory = findCategory(by: angle) }
                }
            }
        )
    }
}

// MARK: - Owner Filter Section

struct OwnerFilterSection: View {
    let owners: [String]
    @Binding var selectedOwners: Set<String>

    private var allSelected: Bool {
        selectedOwners.isEmpty || selectedOwners.count == owners.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "All", isSelected: allSelected) {
                        selectedOwners = []
                    }
                    ForEach(owners, id: \.self) { owner in
                        filterChip(title: owner, isSelected: selectedOwners.contains(owner) || allSelected) {
                            toggle(owner)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func toggle(_ owner: String) {
        if allSelected {
            selectedOwners = Set(owners)
        }
        if selectedOwners.contains(owner) {
            selectedOwners.remove(owner)
        } else {
            selectedOwners.insert(owner)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption).fontWeight(.medium)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(isSelected ? Color.indigo : Color(.secondarySystemBackground))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Owner Pie Chart

struct OwnerPieChart: View {
    let accounts: [Account]
    var selectedOwners: Set<String> = []
    @State private var selectedOwner: String? = nil
    @State private var selectedAngle: Double? = nil

    private let palette: [Color] = [
        .blue, .orange, .pink, .teal, .purple, .cyan, .mint, .indigo, .yellow, .red
    ]

    private var groupedByOwner: [(owner: String, total: Double)] {
        var dict: [String: Double] = [:]
        for account in accounts {
            let value = account.category.isAsset ? account.balance : -account.balance
            if account.owners.isEmpty {
                dict["Unassigned", default: 0] += value
            } else {
                let share = 1.0 / Double(account.owners.count)
                for owner in account.owners {
                    dict[owner, default: 0] += value * share
                }
            }
        }
        let all = dict.sorted { $0.value > $1.value }
            .map { (owner: $0.key, total: $0.value) }
        if selectedOwners.isEmpty { return all }
        return all.filter { selectedOwners.contains($0.owner) }
    }

    private var grandTotal: Double {
        groupedByOwner.reduce(0) { $0 + $1.total }
    }

    private func color(for index: Int) -> Color {
        palette[index % palette.count]
    }

    private var selectedEntry: (owner: String, total: Double, index: Int)? {
        guard let name = selectedOwner,
              let idx = groupedByOwner.firstIndex(where: { $0.owner == name }) else { return nil }
        return (owner: name, total: groupedByOwner[idx].total, index: idx)
    }

    private func findOwner(by angleValue: Double) -> String? {
        var cumulative = 0.0
        for entry in groupedByOwner {
            cumulative += entry.total
            if angleValue <= cumulative { return entry.owner }
        }
        return groupedByOwner.last?.owner
    }

    var body: some View {
        if groupedByOwner.count >= 2 {
            VStack(spacing: 8) {
                ZStack {
                    Chart(Array(groupedByOwner.enumerated()), id: \.element.owner) { index, entry in
                        SectorMark(
                            angle: .value("Amount", entry.total),
                            innerRadius: .ratio(0.55),
                            outerRadius: selectedOwner == entry.owner ? .ratio(1.0) : .ratio(0.92),
                            angularInset: 1.5
                        )
                        .foregroundStyle(color(for: index).opacity(selectedOwner == nil || selectedOwner == entry.owner ? 1.0 : 0.4))
                        .cornerRadius(4)
                    }
                    .chartLegend(.hidden)
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartAngleSelection(value: $selectedAngle)
                    .onChange(of: selectedAngle) { _, newValue in
                        if let angle = newValue {
                            withAnimation(.easeInOut(duration: 0.15)) { selectedOwner = findOwner(by: angle) }
                        } else {
                            withAnimation(.easeInOut(duration: 0.15)) { selectedOwner = nil }
                        }
                    }
                    .frame(height: 160)
                    .padding(.horizontal)

                    if let selected = selectedEntry {
                        VStack(spacing: 2) {
                            Text(selected.owner)
                                .font(.caption.weight(.semibold))
                            Text(selected.total.formatted(.currency(code: "USD")))
                                .font(.caption2.weight(.bold))
                            Text(grandTotal > 0 ? "\(Int((selected.total / grandTotal) * 100))%" : "")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .allowsHitTesting(false)
                    }
                }

                // Legend
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                    ForEach(Array(groupedByOwner.enumerated()), id: \.element.owner) { index, entry in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(color(for: index))
                                .frame(width: 8, height: 8)
                            Text(entry.owner)
                                .font(.caption2)
                                .lineLimit(1)
                            Spacer()
                            Text("\(entry.total.abbreviated) · \(grandTotal > 0 ? "\(Int((entry.total / grandTotal) * 100))%" : "0%")")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal)
            }
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Owner Trend Chart

struct OwnerTrendChart: View {
    let accounts: [Account]
    let owners: [String]
    @State private var selectedDate: Date?

    private let palette: [Color] = [.blue, .orange, .pink, .teal, .purple, .cyan]

    private func color(for owner: String) -> Color {
        guard let idx = owners.firstIndex(of: owner) else { return .gray }
        return palette[idx % palette.count]
    }

    private var allDates: [Date] {
        Set(accounts.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } }).sorted()
    }

    private func ownerHistory(_ owner: String) -> [(date: Date, netWorth: Double)] {
        let ownerAccounts = accounts.filter { $0.isOwnedBy(owner) }
        let accountSnapshots = ownerAccounts.map { ($0, $0.sortedSnapshots) }
        return allDates.map { date in
            let nw = accountSnapshots.reduce(0.0) { total, pair in
                let (account, sorted) = pair
                let share = account.ownerShare(for: owner)
                var lastBalance = 0.0
                for snapshot in sorted {
                    if Calendar.current.startOfDay(for: snapshot.date) <= date {
                        lastBalance = snapshot.balance
                    } else { break }
                }
                return total + (account.category.isAsset ? lastBalance : -lastBalance) * share
            }
            return (date: date, netWorth: nw)
        }
    }

    private struct ChartEntry: Identifiable {
        let id = UUID()
        let owner: String
        let date: Date
        let value: Double
    }

    private var chartData: [ChartEntry] {
        owners.flatMap { owner in
            ownerHistory(owner).map { ChartEntry(owner: owner, date: $0.date, value: $0.netWorth) }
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

    private var selectedEntries: [ChartEntry] {
        guard let selectedDate,
              let nearest = nearestDate(to: selectedDate, in: allDates) else { return [] }
        return chartData.filter { Calendar.current.startOfDay(for: $0.date) == nearest }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Legend
            HStack(spacing: 12) {
                ForEach(owners, id: \.self) { owner in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(color(for: owner)).frame(width: 14, height: 3)
                        Text(owner).font(.caption2)
                    }
                }
            }
            .padding(.horizontal)

            if allDates.count >= 2 {
                Chart {
                    ForEach(chartData) { entry in
                        LineMark(
                            x: .value("Date", entry.date),
                            y: .value("NW", entry.value),
                            series: .value("Owner", entry.owner)
                        )
                        .foregroundStyle(color(for: entry.owner))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2))

                        PointMark(x: .value("Date", entry.date), y: .value("NW", entry.value))
                            .foregroundStyle(color(for: entry.owner))
                            .symbolSize(20)
                    }

                    if let selectedDate, let nearest = nearestDate(to: selectedDate, in: allDates) {
                        RuleMark(x: .value("Date", nearest))
                            .foregroundStyle(Color.secondary.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(nearest.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption2).foregroundStyle(.secondary)
                                    ForEach(selectedEntries) { entry in
                                        HStack(spacing: 6) {
                                            Circle().fill(color(for: entry.owner)).frame(width: 6, height: 6)
                                            Text(entry.owner).font(.caption2)
                                            Spacer()
                                            Text(entry.value.abbreviated).font(.caption.weight(.semibold))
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
                .padding(.horizontal)
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(Color.clear).contentShape(Rectangle())
                            .gesture(
                                LongPressGesture(minimumDuration: 0.2)
                                    .sequenced(before: DragGesture(minimumDistance: 0))
                                    .onChanged { value in
                                        if case .second(true, let drag) = value, let drag,
                                           let plotFrame = proxy.plotFrame {
                                            let frame = geometry[plotFrame]
                                            let x = drag.location.x - frame.origin.x
                                            guard x >= 0, x <= proxy.plotSize.width,
                                                  let date: Date = proxy.value(atX: x) else { return }
                                            selectedDate = date
                                        }
                                    }
                                    .onEnded { _ in selectedDate = nil }
                            )
                    }
                }
            } else {
                Text("Add more balance history to see trends.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Owner Totals Section

struct OwnerTotalsSection: View {
    let accounts: [Account]
    let owners: [String]

    private func ownerAccounts(_ owner: String) -> [Account] {
        accounts.filter { $0.isOwnedBy(owner) }
    }

    private func ownerNetWorth(_ owner: String) -> Double {
        accounts.reduce(0.0) { total, account in
            guard account.isOwnedBy(owner) else { return total }
            let share = account.ownerShare(for: owner)
            return total + (account.category.isAsset ? account.balance : -account.balance) * share
        }
    }

    private func ownerAssets(_ owner: String) -> Double {
        accounts.filter { $0.category.isAsset && $0.isOwnedBy(owner) }
            .reduce(0.0) { $0 + $1.balance * $1.ownerShare(for: owner) }
    }

    private func ownerLiabilities(_ owner: String) -> Double {
        accounts.filter { !$0.category.isAsset && $0.isOwnedBy(owner) }
            .reduce(0.0) { $0 + $1.balance * $1.ownerShare(for: owner) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Net Worth by Owner")
                .font(.headline)
                .padding(.horizontal)

            VStack(spacing: 0) {
                ForEach(owners, id: \.self) { owner in
                    let nw = ownerNetWorth(owner)
                    let assets = ownerAssets(owner)
                    let liabilities = ownerLiabilities(owner)
                    let accountCount = ownerAccounts(owner).count

                    NavigationLink {
                        OwnerDetailView(owner: owner, accounts: ownerAccounts(owner))
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(owner)
                                        .font(.subheadline.weight(.semibold))
                                    Text("· \(accountCount) accounts")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                HStack(spacing: 16) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Assets").font(.caption2).foregroundStyle(.secondary)
                                        Text(assets.abbreviated).font(.caption.weight(.semibold)).foregroundStyle(.green)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Liabilities").font(.caption2).foregroundStyle(.secondary)
                                        Text(liabilities.abbreviated).font(.caption.weight(.semibold)).foregroundStyle(.red)
                                    }
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(nw.formatted(.currency(code: "USD")))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(nw >= 0 ? Color.green : Color.red)
                                Text("Net Worth")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding()
                    }
                    .buttonStyle(.plain)

                    if owner != owners.last {
                        Divider().padding(.leading)
                    }
                }
            }
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
        }
    }
}

// MARK: - Owner Detail View

struct OwnerDetailView: View {
    let owner: String
    let accounts: [Account]
    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var customComparisonDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()

    private func share(for account: Account) -> Double {
        account.ownerShare(for: owner)
    }

    private var netWorth: Double {
        accounts.reduce(0.0) { $0 + (($1.category.isAsset ? $1.balance : -$1.balance) * share(for: $1)) }
    }

    private var totalAssets: Double {
        accounts.filter(\.category.isAsset).reduce(0.0) { $0 + $1.balance * share(for: $1) }
    }

    private var totalLiabilities: Double {
        accounts.filter { !$0.category.isAsset }.reduce(0.0) { $0 + $1.balance * share(for: $1) }
    }

    private var netWorthHistory: [(date: Date, netWorth: Double)] {
        let allDates = Set(accounts.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } }).sorted()
        let accountSnapshots = accounts.map { ($0, $0.sortedSnapshots) }
        return allDates.map { date in
            let nw = accountSnapshots.reduce(0.0) { total, pair in
                let (account, sorted) = pair
                var lastBalance = 0.0
                for snapshot in sorted {
                    if Calendar.current.startOfDay(for: snapshot.date) <= date {
                        lastBalance = snapshot.balance
                    } else { break }
                }
                return total + (account.category.isAsset ? lastBalance : -lastBalance) * share(for: account)
            }
            return (date: date, netWorth: nw)
        }
    }

    private func changeSummary(for account: Account) -> (label: String, positive: Bool)? {
        guard let current = account.sortedSnapshots.last else { return nil }
        let ref: Double?
        switch comparisonPeriod {
        case .principal:
            ref = account.principal == 0 ? nil : account.principal
        default:
            ref = comparisonPeriod.referenceBalance(for: current, in: account.sortedSnapshots, customDate: customComparisonDate)
        }
        guard let ref else { return nil }
        let balance = current.balance * share(for: account)
        let refVal = ref * share(for: account)
        return comparisonPeriod.changeLabel(current: balance, reference: refVal, isLiability: !account.category.isAsset)
    }

    var body: some View {
        List {
            // Summary
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "person.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(owner)
                            .font(.headline)
                        Text(netWorth.formatted(.currency(code: "USD")))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(netWorth >= 0 ? Color.green : Color.red)
                        if let change = nwChange(for: netWorthHistory.last ?? (date: Date(), netWorth: 0)) {
                            Text(change.label)
                                .font(.caption)
                                .foregroundStyle(change.positive ? Color.green : Color.red)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        HStack(spacing: 4) {
                            Text("A").font(.caption2).foregroundStyle(.secondary)
                            Text(totalAssets.abbreviated)
                                .font(.caption.weight(.semibold)).foregroundStyle(.green)
                        }
                        HStack(spacing: 4) {
                            Text("L").font(.caption2).foregroundStyle(.secondary)
                            Text(totalLiabilities.abbreviated)
                                .font(.caption.weight(.semibold)).foregroundStyle(.red)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            // Net worth chart
            if netWorthHistory.count >= 2 {
                Section {
                    NetWorthChartSection(history: netWorthHistory)
                }
            }

            // Net worth history entries
            if !netWorthHistory.isEmpty {
                Section(header: Text("Net Worth History")) {
                    if comparisonPeriod == .customDate {
                        DatePicker("Compare from", selection: $customComparisonDate, displayedComponents: .date)
                            .font(.caption)
                    }
                    ForEach(netWorthHistory.reversed(), id: \.date) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.subheadline)
                                if let change = nwChange(for: entry) {
                                    Text(change.label)
                                        .font(.caption)
                                        .foregroundStyle(change.positive ? Color.green : Color.red)
                                }
                            }
                            Spacer()
                            Text(entry.netWorth.formatted(.currency(code: "USD")))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(entry.netWorth >= 0 ? Color.primary : Color.red)
                        }
                    }
                }
            }

            // Accounts
            Section(header: HStack {
                Text("Accounts")
                Spacer()
            }) {
                ForEach(accounts) { account in
                    NavigationLink(destination: AccountDetailView(account: account)) {
                        HStack {
                            Text(account.category.emoji).font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.name).font(.subheadline)
                                HStack(spacing: 4) {
                                    Text(account.category.rawValue)
                                        .font(.caption).foregroundStyle(.secondary)
                                    if account.isJoint {
                                        Text("· Joint")
                                            .font(.caption).foregroundStyle(.indigo)
                                    }
                                }
                                if let change = changeSummary(for: account) {
                                    Text(change.label)
                                        .font(.caption)
                                        .foregroundStyle(change.positive ? Color.green : Color.red)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text((account.balance * share(for: account)).formatted(.currency(code: "USD")))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(account.category.isAsset ? Color.green : Color.red)
                                if account.isJoint {
                                    Text("\(Int(share(for: account) * 100))% share")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .listStyle(.plain)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Compare", selection: $comparisonPeriod) {
                        ForEach(ComparisonPeriod.dashboardComparisonCases, id: \.self) { period in
                            Text(period.rawValue).tag(period)
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(comparisonPeriod == .customDate ? customComparisonDate.formatted(date: .abbreviated, time: .omitted) : comparisonPeriod.shortLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.indigo)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.indigo)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.indigo.opacity(0.1))
                    .clipShape(Capsule())
                }
            }
        }
    }

    private func nwChange(for entry: (date: Date, netWorth: Double)) -> (label: String, positive: Bool)? {
        guard let idx = netWorthHistory.firstIndex(where: { $0.date == entry.date }) else { return nil }
        let current = entry.netWorth

        let reference: Double?
        switch comparisonPeriod {
        case .previousEntry:
            reference = idx > 0 ? netWorthHistory[idx - 1].netWorth : nil
        case .initialValue:
            reference = idx > 0 ? netWorthHistory.first?.netWorth : nil
        case .principal:
            let totalPrincipal = accounts.reduce(0.0) { $0 + ($1.category.isAsset ? $1.principal : -$1.principal) * share(for: $1) }
            reference = totalPrincipal == 0 ? nil : totalPrincipal
        case .lastMonth:
            let refDate = Calendar.current.date(byAdding: .month, value: -1, to: entry.date)!
            reference = netWorthHistory.last(where: { $0.date <= refDate })?.netWorth
        case .lastQuarter:
            let refDate = Calendar.current.date(byAdding: .month, value: -3, to: entry.date)!
            reference = netWorthHistory.last(where: { $0.date <= refDate })?.netWorth
        case .ytd:
            let startOfYear = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: entry.date))!
            reference = netWorthHistory.last(where: { $0.date <= startOfYear })?.netWorth
        case .lastYear:
            let refDate = Calendar.current.date(byAdding: .year, value: -1, to: entry.date)!
            reference = netWorthHistory.last(where: { $0.date <= refDate })?.netWorth
        case .customDate:
            reference = netWorthHistory.last(where: { $0.date <= customComparisonDate })?.netWorth
        }

        guard let reference else { return nil }
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(pct)))%)",
            positive: diff >= 0
        )
    }
}

// MARK: - Total History View

struct TotalHistoryView: View {
    let title: String
    let accounts: [Account]
    var isAsset: Bool = true
    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var customComparisonDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var chartTimePeriod: ChartTimePeriod = .all

    private var totalHistory: [(date: Date, total: Double)] {
        let allDates = Set(accounts.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } }).sorted()
        let accountSnapshots = accounts.map { ($0, $0.sortedSnapshots) }

        return allDates.map { date in
            let total = accountSnapshots.reduce(0.0) { sum, pair in
                var lastBalance = 0.0
                for snapshot in pair.1 {
                    if Calendar.current.startOfDay(for: snapshot.date) <= date {
                        lastBalance = snapshot.balance
                    } else { break }
                }
                return sum + lastBalance
            }
            return (date: date, total: total)
        }
    }

    private var currentTotal: Double {
        accounts.reduce(0) { $0 + $1.balance }
    }

    private func historyChange(for entry: (date: Date, total: Double)) -> (label: String, positive: Bool)? {
        guard let idx = totalHistory.firstIndex(where: { $0.date == entry.date }) else { return nil }
        let current = entry.total

        let reference: Double?
        switch comparisonPeriod {
        case .previousEntry:
            reference = idx > 0 ? totalHistory[idx - 1].total : nil
        case .initialValue:
            reference = idx > 0 ? totalHistory.first?.total : nil
        case .principal:
            let totalPrincipal = accounts.reduce(0.0) { $0 + $1.principal }
            reference = totalPrincipal == 0 ? nil : totalPrincipal
        case .lastMonth:
            let refDate = Calendar.current.date(byAdding: .month, value: -1, to: entry.date)!
            reference = totalHistory.last(where: { $0.date <= refDate })?.total
        case .lastQuarter:
            let refDate = Calendar.current.date(byAdding: .month, value: -3, to: entry.date)!
            reference = totalHistory.last(where: { $0.date <= refDate })?.total
        case .ytd:
            let startOfYear = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: entry.date))!
            reference = totalHistory.last(where: { $0.date <= startOfYear })?.total
        case .lastYear:
            let refDate = Calendar.current.date(byAdding: .year, value: -1, to: entry.date)!
            reference = totalHistory.last(where: { $0.date <= refDate })?.total
        case .customDate:
            reference = totalHistory.last(where: { $0.date <= customComparisonDate })?.total
        }

        guard let reference else { return nil }
        return comparisonPeriod.changeLabel(current: current, reference: reference, isLiability: !isAsset)
    }

    /// Header change — reflects the chart's time period selection
    private var headerChange: (label: String, positive: Bool)? {
        guard let last = totalHistory.last else { return nil }
        let current = last.total

        let reference: Double?
        if chartTimePeriod == .prev {
            guard totalHistory.count >= 2 else { return nil }
            reference = totalHistory[totalHistory.count - 2].total
        } else if let startDate = chartTimePeriod.startDate {
            reference = totalHistory.first(where: { $0.date >= startDate })?.total
                ?? totalHistory.last(where: { $0.date <= startDate })?.total
        } else {
            reference = totalHistory.first?.total
        }

        guard let reference, reference != current else { return nil }
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        let isPositive = isAsset ? diff >= 0 : diff <= 0
        let displayDiff = isAsset ? diff : -diff
        let displaySign = displayDiff >= 0 ? "+" : ""
        return (
            label: "\(displaySign)\(displayDiff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(pct)))%) · \(chartTimePeriod.rawValue)",
            positive: isPositive
        )
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 4) {
                    Text(title)
                        .font(.caption).foregroundStyle(.secondary)
                    Text(currentTotal.formatted(.currency(code: "USD")))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(isAsset ? Color.green : Color.red)
                    if let change = headerChange {
                        Text(change.label)
                            .font(.caption)
                            .foregroundStyle(change.positive ? Color.green : Color.red)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            if totalHistory.count >= 2 {
                Section {
                    NetWorthChartSection(
                        history: totalHistory.map { (date: $0.date, netWorth: $0.total) },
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
                ForEach(totalHistory.reversed(), id: \.date) { entry in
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
                    }
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .listStyle(.plain)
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

    private var totalHistoryTitle: String {
        (accounts.first?.category.isAsset ?? true) ? "All Assets History" : "All Liabilities History"
    }

    private var isAssetSet: Bool {
        accounts.first?.category.isAsset ?? true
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

                if !accounts.isEmpty {
                    NavigationLink {
                        TotalHistoryView(
                            title: totalHistoryTitle,
                            accounts: accounts,
                            isAsset: isAssetSet
                        )
                    } label: {
                        HStack {
                            Text("Total")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Spacer()
                            Text(grandTotal.formatted(.currency(code: "USD")))
                                .font(.subheadline)
                                .fontWeight(.bold)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding()
                        .background(Color.gray.opacity(0.05))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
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
            }
            .background(Color(.systemBackground))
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
    @State private var customComparisonDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var sortOption: AccountSortOption = .valueHighToLow
    @State private var selectedSeries: Set<String> = []  // empty = all visible
    @State private var timePeriod: ChartTimePeriod = .all
    @State private var selectedOwner: String? = nil

    /// Distinct non-empty owner names across all accounts in this category
    private var owners: [String] {
        Array(Set(accounts.flatMap { $0.owners })).sorted()
    }

    private var filteredAccounts: [Account] {
        guard let owner = selectedOwner else { return accounts }
        return accounts.filter { $0.isOwnedBy(owner) }
    }

    /// Names of accounts that have 2+ snapshots (enough for a trend line)
    private var accountsWithHistory: [Account] {
        filteredAccounts.filter { $0.sortedSnapshots.count >= 2 }
    }

    /// True if a series name is visible (empty selectedSeries = all visible)
    private func isVisible(_ name: String) -> Bool {
        selectedSeries.isEmpty || selectedSeries.contains(name)
    }

    private var categoryHistory: [(date: Date, balance: Double)] {
        let allDates = Set(filteredAccounts.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } })
            .filter { timePeriod.startDate == nil || $0 >= timePeriod.startDate! }
            .sorted()

        // Pre-sort snapshots once per account
        let accountSnapshots = filteredAccounts.map { ($0, $0.sortedSnapshots) }

        return allDates.map { date in
            let total = accountSnapshots.reduce(0.0) { sum, pair in
                var lastBalance = 0.0
                for snapshot in pair.1 {
                    if Calendar.current.startOfDay(for: snapshot.date) <= date {
                        lastBalance = snapshot.balance
                    } else { break }
                }
                return sum + lastBalance
            }
            return (date: date, balance: total)
        }
    }

    private var sortedAccounts: [Account] {
        let metricsMap = Dictionary(uniqueKeysWithValues: filteredAccounts.map { ($0.id, sortMetric(for: $0)) })
        return filteredAccounts.sorted { lhs, rhs in
            let lhsMetric = metricsMap[lhs.id] ?? (changeValue: -.infinity, percentValue: -.infinity)
            let rhsMetric = metricsMap[rhs.id] ?? (changeValue: -.infinity, percentValue: -.infinity)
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
                if lhsMetric.percentValue != rhsMetric.percentValue {
                    return lhsMetric.percentValue > rhsMetric.percentValue
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .changeValue:
                if lhsMetric.changeValue != rhsMetric.changeValue {
                    return lhsMetric.changeValue > rhsMetric.changeValue
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }

    /// Overall change for the category total — reflects chart time period
    private var overallCategoryChange: (label: String, positive: Bool)? {
        guard let last = categoryHistory.last else { return nil }
        let current = last.balance

        let reference: Double?
        if timePeriod == .prev {
            guard categoryHistory.count >= 2 else { return nil }
            reference = categoryHistory[categoryHistory.count - 2].balance
        } else if let startDate = timePeriod.startDate {
            reference = categoryHistory.first(where: { $0.date >= startDate })?.balance
                ?? categoryHistory.last(where: { $0.date <= startDate })?.balance
        } else {
            // All: compare to first entry
            reference = categoryHistory.first?.balance
        }

        guard let reference, reference != current else { return nil }
        let label = comparisonPeriod.changeLabel(current: current, reference: reference, isLiability: !category.isAsset)
        // Append time period indicator
        return (label: "\(label.label) · \(timePeriod.rawValue)", positive: label.positive)
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    Text(category.emoji)
                        .font(.system(size: 28))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.rawValue)
                            .font(.headline)
                        Text(filteredAccounts.reduce(0) { $0 + $1.balance }.formatted(.currency(code: "USD")))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(category.isAsset ? Color.green : Color.red)
                        if let change = overallCategoryChange {
                            Text(change.label)
                                .font(.caption)
                                .foregroundStyle(change.positive ? Color.green : Color.red)
                        }
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            // Owner filter
            if owners.count >= 2 {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            filterChip(name: "All Owners", isSelected: selectedOwner == nil) {
                                selectedOwner = nil
                                selectedSeries = []
                            }
                            ForEach(owners, id: \.self) { owner in
                                filterChip(name: owner, isSelected: selectedOwner == owner) {
                                    selectedOwner = selectedOwner == owner ? nil : owner
                                    selectedSeries = []
                                }
                            }
                        }
                    }
                }
            }

            if categoryHistory.count >= 2 {
                Section {
                    // Filter chips
                    if accountsWithHistory.count >= 2 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                filterChip(name: "All", isSelected: selectedSeries.isEmpty) {
                                    selectedSeries = []
                                }
                                ForEach(accountsWithHistory, id: \.id) { account in
                                    filterChip(name: account.name, isSelected: isVisible(account.name) && !selectedSeries.isEmpty) {
                                        toggleSeries(account.name)
                                    }
                                }
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                        }
                    }

                    ChartTimePeriodPicker(selected: $timePeriod)
                    CategoryMultiSeriesChart(
                        category: category,
                        totalHistory: categoryHistory,
                        accounts: accountsWithHistory,
                        selectedSeries: selectedSeries
                    )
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
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .listStyle(.plain)
    }

    private func filterChip(name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name)
                .font(.caption)
                .fontWeight(.medium)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? Color.indigo : Color(.secondarySystemBackground))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func toggleSeries(_ name: String) {
        // If coming from "all", select only this one
        if selectedSeries.isEmpty {
            selectedSeries = Set(accountsWithHistory.map(\.name))
        }
        if selectedSeries.contains(name) {
            selectedSeries.remove(name)
            if selectedSeries.isEmpty { selectedSeries = [] }
        } else {
            selectedSeries.insert(name)
        }
    }

    private var historyHeader: some View {
        HStack {
            Text("Category History")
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
        }
    }

    private func categoryHistoryChange(for entry: (date: Date, balance: Double)) -> (label: String, positive: Bool)? {
        guard let idx = categoryHistory.firstIndex(where: { $0.date == entry.date }) else { return nil }

        let reference: Double?
        switch comparisonPeriod {
        case .principal:
            let totalPrincipal = filteredAccounts.reduce(0.0) { $0 + $1.principal }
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
        case .customDate:
            reference = categoryHistory.last(where: { $0.date <= customComparisonDate })?.balance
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
            reference = comparisonPeriod.referenceBalance(for: currentSnapshot, in: account.sortedSnapshots, customDate: customComparisonDate)
        }

        guard let reference else { return nil }

        let rawDiff = currentSnapshot.balance - reference
        let displayDiff = category.isAsset ? rawDiff : -rawDiff
        let percentValue = reference != 0 ? abs((rawDiff / reference) * 100) : 0
        let positive = category.isAsset ? rawDiff >= 0 : rawDiff <= 0

        return (displayDiff, percentValue, positive)
    }
}

struct CategoryMultiSeriesChart: View {
    let category: AccountCategory
    let totalHistory: [(date: Date, balance: Double)]
    let accounts: [Account]
    let selectedSeries: Set<String>
    @State private var selectedDate: Date?

    private let palette: [Color] = [.indigo, .orange, .teal, .pink, .purple, .cyan, .mint, .yellow]

    private func color(for name: String) -> Color {
        // "Total" always gets the first slot, accounts get the rest
        if name == "Total" { return .indigo }
        let idx = accounts.firstIndex(where: { $0.name == name }) ?? 0
        return palette[(idx + 1) % palette.count]
    }

    private func trendColor(for history: [(date: Date, balance: Double)], name: String) -> Color {
        guard history.count >= 2 else { return .green }
        let first = history.first!.balance
        let last = history.last!.balance
        let isDecreasing = last < first
        return category.isAsset ? (isDecreasing ? .red : .green) : (isDecreasing ? .green : .red)
    }

    private func displayValue(_ balance: Double) -> Double {
        category.isAsset ? balance : -balance
    }

    private func accountHistory(for account: Account) -> [(date: Date, balance: Double)] {
        let allDates = Set(totalHistory.map { $0.date }).sorted()
        let sorted = account.sortedSnapshots
        return allDates.map { date in
            var lastBalance = 0.0
            for snapshot in sorted {
                if Calendar.current.startOfDay(for: snapshot.date) <= date {
                    lastBalance = snapshot.balance
                } else { break }
            }
            return (date: date, balance: lastBalance)
        }
    }

    /// All series to plot: "Total" + each individual account if selected
    private var visibleSeries: [(name: String, history: [(date: Date, balance: Double)])] {
        let showAll = selectedSeries.isEmpty
        var result: [(String, [(date: Date, balance: Double)])] = []

        // Always show Total if "All" selected or "Total" is in selectedSeries
        if showAll || selectedSeries.contains("Total") {
            result.append(("Total", totalHistory))
        }

        // Add individual accounts
        for account in accounts {
            if showAll || selectedSeries.contains(account.name) {
                result.append((account.name, accountHistory(for: account)))
            }
        }
        return result
    }

    private struct ChartEntry: Identifiable {
        let id = UUID()
        let seriesName: String
        let date: Date
        let value: Double
    }

    private var chartData: [ChartEntry] {
        visibleSeries.flatMap { name, history in
            history.map { entry in
                ChartEntry(seriesName: name, date: entry.date, value: displayValue(entry.balance))
            }
        }
    }

    private var allValues: [Double] { chartData.map { $0.value } }

    private var minValue: Double {
        let lo = allValues.min() ?? 0
        let hi = allValues.max() ?? 0
        if lo == hi { return lo - 100 }
        return lo - (hi - lo) * 0.05
    }

    private var maxValue: Double {
        let lo = allValues.min() ?? 0
        let hi = allValues.max() ?? 0
        if lo == hi { return hi + 100 }
        return hi + (hi - lo) * 0.05
    }

    private var selectedEntries: [ChartEntry] {
        guard let selectedDate,
              let nearest = nearestDate(to: selectedDate, in: chartData.map(\.date)) else { return [] }
        return chartData.filter { Calendar.current.startOfDay(for: $0.date) == Calendar.current.startOfDay(for: nearest) }
            .sorted { $0.value > $1.value }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Legend
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(visibleSeries, id: \.0) { name, history in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(name == "Total" ? trendColor(for: history, name: name) : color(for: name))
                            .frame(width: 16, height: 3)
                        Text(name)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
            .padding(.bottom, 4)

            Chart {
                ForEach(chartData) { entry in
                    LineMark(
                        x: .value("Date", entry.date),
                        y: .value("Balance", entry.value)
                    )
                    .foregroundStyle(by: .value("Series", entry.seriesName))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: entry.seriesName == "Total" ? 2.5 : 1.5,
                                          dash: entry.seriesName == "Total" ? [] : []))

                    PointMark(
                        x: .value("Date", entry.date),
                        y: .value("Balance", entry.value)
                    )
                    .foregroundStyle(by: .value("Series", entry.seriesName))
                    .symbolSize(entry.seriesName == "Total" ? 30 : 20)
                }

                if let selectedDate,
                   let nearest = nearestDate(to: selectedDate, in: chartData.map(\.date)) {
                    RuleMark(x: .value("Selected", nearest))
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
                                            .fill(entry.seriesName == "Total"
                                                  ? trendColor(for: totalHistory, name: "Total")
                                                  : color(for: entry.seriesName))
                                            .frame(width: 6, height: 6)
                                        Text(entry.seriesName)
                                            .font(.caption2)
                                        Spacer()
                                        Text((category.isAsset ? entry.value : -entry.value)
                                            .formatted(.currency(code: "USD")))
                                            .font(.caption.weight(.semibold))
                                    }
                                }
                            }
                            .padding(8)
                            .frame(minWidth: 180)
                            .background(Color(.systemBackground))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                }
            }
            .chartForegroundStyleScale(
                domain: visibleSeries.map { $0.name },
                range: visibleSeries.map { name, history in
                    name == "Total" ? trendColor(for: history, name: name) : color(for: name)
                }
            )
            .chartLegend(.hidden)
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
            .chartYScale(domain: minValue...maxValue)
            .frame(height: 240)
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
                                .onEnded { _ in selectedDate = nil }
                        )
                }
            }
        }
        .padding(.vertical, 8)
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
