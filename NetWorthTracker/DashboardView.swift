import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var storeManager: StoreManager
    @Query private var accounts: [Account]
    @Query(sort: \W2Record.year) private var w2Records: [W2Record]
    @Query(sort: \TaxReturn.year) private var taxReturns: [TaxReturn]
    @Query private var otherIncomes: [OtherIncome]

    @State private var showingAddSheet = false
    @State private var showingSettings = false
    @State private var showingCustomDatePicker = false
    @State private var showingPaywall = false
    @State private var accountToEdit: Account? = nil
    @State private var showingExporter = false
    @State private var showingImporter = false
    @State private var shareURL: IdentifiableURL? = nil
    @State private var exportDocument = AccountsCSVDocument(text: "")
    @State private var transferStatusMessage = ""
    @State private var showingTransferStatus = false
    @State private var sortOption: AccountSortOption = .name
    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var customComparisonDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var chartTimePeriod: ChartTimePeriod = .all
    @State private var showingDeleteAllConfirmation = false
    @State private var filterCategories: Set<AccountCategory> = []
    @State private var filterOwners: Set<String> = []
    @State private var showsAllCategories = true
    @State private var showsAllOwners = true

    // MARK: - Filter

    private var owners: [String] {
        Array(Set(accounts.flatMap { $0.owners })).sorted()
    }

    private var categories: [AccountCategory] {
        Array(Set(accounts.map(\.category))).sorted { $0.rawValue < $1.rawValue }
    }

    private var filteredAccounts: [Account] {
        accounts.filter { account in
            if !showsAllCategories && !filterCategories.contains(account.category) { return false }
            if !showsAllOwners && !filterOwners.contains(where: { account.isOwnedBy($0) }) { return false }
            return true
        }
    }

    private var isFiltered: Bool { !showsAllCategories || !showsAllOwners }

    private var filterLabel: String {
        var parts: [String] = []
        if !showsAllCategories, !filterCategories.isEmpty {
            parts.append(filterCategories.map(\.rawValue).sorted().joined(separator: ", "))
        }
        if !showsAllOwners, !filterOwners.isEmpty {
            parts.append(filterOwners.sorted().joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    private func ownerShareMultiplier(_ account: Account) -> Double {
        // When filtering by a single owner, split joint accounts
        if !showsAllOwners, filterOwners.count == 1, let owner = filterOwners.first {
            return account.ownerShare(for: owner)
        }
        return 1.0
    }

    private var selectedOwnerName: String? {
        guard !showsAllOwners, filterOwners.count == 1 else { return nil }
        return filterOwners.first
    }

    private func displayBalance(for account: Account) -> Double {
        account.balance * ownerShareMultiplier(account)
    }

    private func displayOwner(for account: Account) -> String {
        guard let selectedOwnerName, account.isOwnedBy(selectedOwnerName) else {
            return account.ownerDisplay
        }
        return selectedOwnerName
    }

    private var totalAssets: Double {
        filteredAccounts.filter { $0.category.isAsset }.reduce(0) { $0 + $1.balance * ownerShareMultiplier($1) }
    }

    private var totalLiabilities: Double {
        filteredAccounts.filter { !$0.category.isAsset }.reduce(0) { $0 + $1.balance * ownerShareMultiplier($1) }
    }

    private var netWorth: Double {
        totalAssets - totalLiabilities
    }

    private var netPrincipal: Double {
        filteredAccounts.reduce(0) { $0 + ($1.category.isAsset ? $1.trackedPrincipal : -$1.trackedPrincipal) * ownerShareMultiplier($1) }
    }

    private var netWorthHistory: [(date: Date, netWorth: Double)] {
        let series = filteredAccounts.map { SnapshotTimeline.sortedPoints(from: $0.snapshots) }
        let weights = filteredAccounts.map { account in
            (account.category.isAsset ? 1.0 : -1.0) * ownerShareMultiplier(account)
        }
        let history = SnapshotTimeline.aggregateHistory(series: series, weights: weights)
        return history.map { (date: $0.date, netWorth: $0.total) }
    }

    private var sortedAccounts: [Account] {
        // Pre-compute sort metrics to avoid recalculating during sort comparisons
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
                let lhsBalance = displayBalance(for: lhs)
                let rhsBalance = displayBalance(for: rhs)
                if lhsBalance != rhsBalance {
                    return lhsBalance > rhsBalance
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

    private var netWorthChangeSummary: (label: String, positive: Bool)? {
        guard let currentEntry = netWorthHistory.last else { return nil }
        return netWorthChange(for: currentEntry, using: comparisonPeriod)
    }

    /// Hero card % change — reflects the chart time period
    private var heroChangeSummary: (label: String, positive: Bool)? {
        guard let currentEntry = netWorthHistory.last else { return nil }
        let current = currentEntry.netWorth

        let reference: Double?
        if chartTimePeriod == .prev {
            // Prev: compare to the previous entry in history
            reference = netWorthHistory.count >= 2 ? netWorthHistory[netWorthHistory.count - 2].netWorth : nil
        } else if let startDate = chartTimePeriod.startDate {
            reference = netWorthHistory.first(where: { $0.date >= startDate })?.netWorth
                ?? netWorthHistory.last(where: { $0.date <= startDate })?.netWorth
        } else {
            // All: compare to the first entry
            reference = netWorthHistory.first?.netWorth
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
        NavigationStack {
            List {
                // Filters + Hero in one section to reduce spacing
                Section {
                    if owners.count >= 2 {
                        if storeManager.isPremium {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ownerChip(name: "Household", isSelected: showsAllOwners) {
                                        toggleAllOwners()
                                    }
                                    ForEach(owners, id: \.self) { ownerName in
                                        let isSelected = showsAllOwners || filterOwners.contains(ownerName)
                                        ownerChip(name: ownerName, isSelected: isSelected) {
                                            toggleOwnerFilter(ownerName)
                                        }
                                    }
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 0, trailing: 16))
                        } else {
                            Button { showingPaywall = true } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "lock.fill").font(.caption2)
                                    Text("Filter by owner")
                                        .font(.caption)
                                    Spacer()
                                    Text("Premium")
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    if categories.count >= 2 {
                        if storeManager.isPremium {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ownerChip(name: "All", isSelected: showsAllCategories) {
                                        toggleAllCategories()
                                    }
                                    ForEach(categories, id: \.self) { cat in
                                        let isSelected = showsAllCategories || filterCategories.contains(cat)
                                        ownerChip(name: "\(cat.emoji) \(cat.rawValue)", isSelected: isSelected) {
                                            toggleCategoryFilter(cat)
                                        }
                                    }
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        } else {
                            Button { showingPaywall = true } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "lock.fill").font(.caption2)
                                    Text("Filter by category")
                                        .font(.caption)
                                    Spacer()
                                    Text("Premium")
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    VStack(spacing: 8) {
                        NetWorthHeroCard(
                            netWorth: netWorth,
                            totalAssets: totalAssets,
                            totalLiabilities: totalLiabilities,
                            changeSummary: heroChangeSummary
                        )
                        
                        HStack(spacing: 16) {
                            SummaryCard(title: "Assets", amount: totalAssets, color: .green)
                            SummaryCard(title: "Liabilities", amount: totalLiabilities, color: .red)
                        }

                        if netWorthHistory.count > 1 {
                            NetWorthChartSection(history: netWorthHistory, timePeriod: $chartTimePeriod)
                        }


                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                Section(header: HStack {
                    Text("Net Worth")
                    Spacer()
                    Menu {
                        ForEach(ComparisonPeriod.netWorthComparisonCases, id: \.self) { period in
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
                }) {
                    NavigationLink {
                        NetWorthDetailView(
                            netWorth: netWorth,
                            totalAssets: totalAssets,
                            totalLiabilities: totalLiabilities,
                            history: netWorthHistory,
                            initialComparisonPeriod: comparisonPeriod,
                            netPrincipal: netPrincipal,
                            lastUpdated: filteredAccounts.compactMap { $0.sortedSnapshots.last?.date }.max()
                        )
                    } label: {
                        NetWorthHistoryRow(
                            netWorth: netWorth,
                            changeSummary: netWorthChangeSummary
                        )
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                Section(header: HStack {
                    Text("Accounts")
                    Spacer()
                    HStack(spacing: 8) {
                        Menu {
                            Picker("Sort by", selection: $sortOption) {
                                ForEach(AccountSortOption.allCases, id: \.self) { option in
                                    Text(option.rawValue).tag(option)
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.indigo)
                                .padding(6)
                                .background(Color.indigo.opacity(0.1))
                                .clipShape(Circle())
                        }
                    }
                }) {
                    if sortedAccounts.isEmpty {
                        EmptyDashboardPrompt()
                    } else {
                        ForEach(sortedAccounts) { account in
                            NavigationLink(destination: AccountDetailView(account: account)) {
                                AccountRow(
                                    account: account,
                                    changeSummary: changeSummary(for: account),
                                    displayedBalance: displayBalance(for: account),
                                    displayedOwner: displayOwner(for: account)
                                )
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    modelContext.delete(account)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    accountToEdit = account
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(.indigo)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Net Worth")
            .listStyle(.insetGrouped)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 12) {
                        Button { showingSettings = true } label: {
                            Image(systemName: "gearshape")
                        }

                        Menu {
                            Button {
                                if storeManager.isPremium {
                                    prepareShareFile()
                                } else {
                                    showingPaywall = true
                                }
                            } label: {
                                if storeManager.isPremium {
                                    Label("Share CSV", systemImage: "square.and.arrow.up")
                                } else {
                                    Label("Share CSV", systemImage: "lock.fill")
                                }
                            }
                            Button {
                                if storeManager.isPremium {
                                    exportDocument = AccountsCSVDocument(text: AccountsCSVCodec.export(
                                        accounts: accounts, w2Records: w2Records, taxReturns: taxReturns, otherIncomes: otherIncomes))
                                    showingExporter = true
                                } else {
                                    showingPaywall = true
                                }
                            } label: {
                                if storeManager.isPremium {
                                    Label("Export CSV", systemImage: "arrow.down.doc")
                                } else {
                                    Label("Export CSV", systemImage: "lock.fill")
                                }
                            }
                            Button {
                                if storeManager.isPremium {
                                    showingImporter = true
                                } else {
                                    showingPaywall = true
                                }
                            } label: {
                                if storeManager.isPremium {
                                    Label("Import CSV", systemImage: "arrow.up.doc")
                                } else {
                                    Label("Import CSV", systemImage: "lock.fill")
                                }
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up.on.square")
                        }

                        Button(role: .destructive) {
                            showingDeleteAllConfirmation = true
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showingPaywall) {
                PaywallView()
            }
            .sheet(isPresented: $showingCustomDatePicker) {
                NavigationStack {
                    Form {
                        DatePicker("Compare from", selection: $customComparisonDate, displayedComponents: .date)
                    }
                    .navigationTitle("Custom Date")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingCustomDatePicker = false }
                        }
                    }
                }
                .presentationDetents([.height(250)])
            }
            .onChange(of: comparisonPeriod) { _, newValue in
                if newValue == .customDate {
                    showingCustomDatePicker = true
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                AccountFormView(defaultDate: accounts.flatMap { $0.snapshots }.map(\.date).max())
            }
            .sheet(item: $accountToEdit) { account in
                AccountFormView(account: account)
                    .id(account.id)
            }
            .sheet(item: $shareURL) { item in
                ShareSheet(activityItems: [item.url])
            }
            .fileExporter(
                isPresented: $showingExporter,
                document: exportDocument,
                contentType: .commaSeparatedText,
                defaultFilename: "NetWorthTracker-Export"
            ) { result in
                switch result {
                case .success:
                    transferStatusMessage = "Exported your data as an Excel-compatible CSV."
                case .failure(let error):
                    transferStatusMessage = error.localizedDescription
                }
                showingTransferStatus = true
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.commaSeparatedText, .plainText]
            ) { result in
                handleImport(result: result)
            }
            .alert("Data Transfer", isPresented: $showingTransferStatus) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(transferStatusMessage)
            }
            .alert("Delete All Data?", isPresented: $showingDeleteAllConfirmation) {
                Button("Delete All", role: .destructive) {
                    deleteAllData()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This will permanently delete all accounts and their balance history. This cannot be undone.")
            }
            .onAppear {
                AnalyticsService.shared.logDashboardLoadedIfNeeded()
            }
        }
    }

    private func deleteAllData() {
        for account in accounts {
            modelContext.delete(account)
        }
        for record in w2Records {
            modelContext.delete(record)
        }
        for tr in taxReturns {
            modelContext.delete(tr)
        }
        for inc in otherIncomes {
            modelContext.delete(inc)
        }
    }

    private func handleImport(result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let data = try Data(contentsOf: url)
            guard let csvText = String(data: data, encoding: .utf8) else {
                throw CocoaError(.fileReadCorruptFile)
            }

            let importedRows = try AccountsCSVCodec.import(csvText: csvText, into: modelContext)
            transferStatusMessage = "Imported \(importedRows) row(s) from CSV."
        } catch {
            transferStatusMessage = error.localizedDescription
        }

        showingTransferStatus = true
    }

    private func toggleAllOwners() {
        if showsAllOwners {
            showsAllOwners = false
            filterOwners.removeAll()
        } else {
            showsAllOwners = true
            filterOwners = Set(owners)
        }
    }

    private func toggleOwnerFilter(_ owner: String) {
        if showsAllOwners {
            showsAllOwners = false
            filterOwners.removeAll()
        }
        if filterOwners.contains(owner) {
            filterOwners.remove(owner)
        } else {
            filterOwners.insert(owner)
        }
        if filterOwners.count == owners.count {
            showsAllOwners = true
        } else {
            showsAllOwners = false
        }
    }

    private func toggleAllCategories() {
        if showsAllCategories {
            showsAllCategories = false
            filterCategories.removeAll()
        } else {
            showsAllCategories = true
            filterCategories = Set(categories)
        }
    }

    private func toggleCategoryFilter(_ cat: AccountCategory) {
        if showsAllCategories {
            showsAllCategories = false
            filterCategories.removeAll()
        }
        if filterCategories.contains(cat) {
            filterCategories.remove(cat)
        } else {
            filterCategories.insert(cat)
        }
        if filterCategories.count == categories.count {
            showsAllCategories = true
        } else {
            showsAllCategories = false
        }
    }

    private func ownerChip(name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? Color.indigo : Color(.secondarySystemBackground))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func prepareShareFile() {
        do {
            let url = try AccountsCSVCodec.exportFileURL(accounts: accounts, w2Records: w2Records, taxReturns: taxReturns, otherIncomes: otherIncomes)
            shareURL = IdentifiableURL(url: url)
        } catch {
            transferStatusMessage = error.localizedDescription
            showingTransferStatus = true
        }
    }

    private func changeSummary(for account: Account) -> (label: String, positive: Bool)? {
        guard let metric = changeMetric(for: account, using: comparisonPeriod) else { return nil }
        let sign = metric.changeValue >= 0 ? "+" : ""
        return (
            label: "\(sign)\(metric.changeValue.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(metric.percentValue)))%)",
            positive: metric.positive
        )
    }

    private func sortMetric(for account: Account) -> (changeValue: Double, percentValue: Double) {
        guard let metric = changeMetric(for: account, using: comparisonPeriod) else {
            return (changeValue: -.infinity, percentValue: -.infinity)
        }

        return (changeValue: metric.changeValue, percentValue: metric.percentValue)
    }

    private func changeMetric(for account: Account, using period: ComparisonPeriod) -> (changeValue: Double, percentValue: Double, positive: Bool)? {
        guard let currentSnapshot = account.sortedSnapshots.last else { return nil }

        let reference: Double?
        switch period {
        case .principal:
            let principal = account.trackedPrincipal * ownerShareMultiplier(account)
            reference = principal == 0 ? nil : principal
        default:
            reference = period.referenceBalance(for: currentSnapshot, in: account.sortedSnapshots, customDate: customComparisonDate)
                .map { $0 * ownerShareMultiplier(account) }
        }

        guard let reference else { return nil }

        let current = currentSnapshot.balance * ownerShareMultiplier(account)
        let rawDiff = current - reference
        let isLiability = !account.category.isAsset
        let displayDiff = isLiability ? -rawDiff : rawDiff
        let percentValue = reference != 0 ? abs((rawDiff / reference) * 100) : 0
        let positive = isLiability ? rawDiff <= 0 : rawDiff >= 0

        return (
            changeValue: displayDiff,
            percentValue: percentValue,
            positive: positive
        )
    }

    private func netWorthChange(for entry: (date: Date, netWorth: Double), using period: ComparisonPeriod) -> (label: String, positive: Bool)? {
        guard let idx = netWorthHistory.firstIndex(where: { $0.date == entry.date }) else { return nil }
        let current = entry.netWorth

        let reference: Double?
        switch period {
        case .previousEntry:
            reference = idx > 0 ? netWorthHistory[idx - 1].netWorth : nil
        case .initialValue:
            reference = idx > 0 ? netWorthHistory.first?.netWorth : nil
        case .principal:
            let np = netPrincipal
            reference = np == 0 ? nil : np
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

struct NetWorthHomeCard: View {
    let netWorth: Double
    let totalAssets: Double
    let totalLiabilities: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Net Worth")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(netWorth.formatted(.currency(code: "USD")))
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(netWorth >= 0 ? Color.primary : Color.red)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 12) {
                compactSummary(title: "Assets", amount: totalAssets, color: .green)
                compactSummary(title: "Liabilities", amount: totalLiabilities, color: .red)
            }

            Text("Tap to view net worth history")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: Color.black.opacity(0.04), radius: 10, y: 4)
    }

    private func compactSummary(title: String, amount: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(amount.formatted(.currency(code: "USD")))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct NetWorthHeroCard: View {
    let netWorth: Double
    let totalAssets: Double
    let totalLiabilities: Double
    let changeSummary: (label: String, positive: Bool)?

    var body: some View {
        VStack(spacing: 8) {
            Text("Total Net Worth")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(netWorth.formatted(.currency(code: "USD")))
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .foregroundStyle(netWorth >= 0 ? Color.primary : Color.red)
            if let changeSummary {
                Text(changeSummary.label)
                    .font(.subheadline)
                    .foregroundStyle(changeSummary.positive ? Color.green : Color.red)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

struct NetWorthHistoryRow: View {
    let netWorth: Double
    let changeSummary: (label: String, positive: Bool)?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Net Worth History")
                    .font(.subheadline.weight(.semibold))
                Text("View all net worth entries and trend")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let changeSummary {
                    Text(changeSummary.label)
                        .font(.caption)
                        .foregroundStyle(changeSummary.positive ? Color.green : Color.red)
                }
            }

            Spacer()

            Text(netWorth.formatted(.currency(code: "USD")))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(netWorth >= 0 ? Color.primary : Color.red)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.indigo.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.indigo.opacity(0.15), lineWidth: 1)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct DashboardControlsRow: View {
    @Binding var sortOption: AccountSortOption
    let onShare: () -> Void
    let onExport: () -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Menu {
                        Picker("Sort by", selection: $sortOption) {
                            ForEach(AccountSortOption.allCases, id: \.self) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        controlChip("Sort", systemImage: "arrow.up.arrow.down")
                    }

                    Menu {
                        Button("Share CSV", action: onShare)
                        Button("Export CSV", action: onExport)
                        Button("Import CSV", action: onImport)
                    } label: {
                        controlChip("Transfer", systemImage: "square.and.arrow.up.on.square")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func controlChip(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground))
            .clipShape(Capsule())
    }
}

struct NetWorthDetailView: View {
    let netWorth: Double
    let totalAssets: Double
    let totalLiabilities: Double
    let history: [(date: Date, netWorth: Double)]
    var initialComparisonPeriod: ComparisonPeriod = .previousEntry
    let netPrincipal: Double
    let lastUpdated: Date?

    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var chartTimePeriod: ChartTimePeriod = .all

    init(netWorth: Double, totalAssets: Double, totalLiabilities: Double,
         history: [(date: Date, netWorth: Double)], initialComparisonPeriod: ComparisonPeriod = .previousEntry,
         netPrincipal: Double = 0, lastUpdated: Date? = nil) {
        self.netWorth = netWorth
        self.totalAssets = totalAssets
        self.totalLiabilities = totalLiabilities
        self.history = history
        self.initialComparisonPeriod = initialComparisonPeriod
        self.netPrincipal = netPrincipal
        self.lastUpdated = lastUpdated
        self._comparisonPeriod = State(initialValue: initialComparisonPeriod)
    }

    @State private var customComparisonDate: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()

    private var allTimeHigh: Double? {
        history.map { $0.netWorth }.max()
    }

    private var allTimeHighDate: Date? {
        guard let ath = allTimeHigh else { return nil }
        return history.first(where: { $0.netWorth == ath })?.date
    }

    /// Header change — reflects the chart's time period
    private var headerChange: (label: String, positive: Bool)? {
        guard let last = history.last else { return nil }
        let current = last.netWorth

        let reference: Double?
        if chartTimePeriod == .prev {
            guard history.count >= 2 else { return nil }
            reference = history[history.count - 2].netWorth
        } else if let startDate = chartTimePeriod.startDate {
            reference = history.first(where: { $0.date >= startDate })?.netWorth
                ?? history.last(where: { $0.date <= startDate })?.netWorth
        } else {
            reference = history.first?.netWorth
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

    private func nwBadge(title: String, value: String, highlight: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(highlight ? Color.orange : Color.secondary)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(highlight ? Color.orange : Color.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(highlight ? Color.orange.opacity(0.1) : Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Text("Total Net Worth")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(netWorth.formatted(.currency(code: "USD")))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(netWorth >= 0 ? Color.primary : Color.red)

                    if let change = headerChange {
                        Text(change.label)
                            .font(.caption)
                            .foregroundStyle(change.positive ? Color.green : Color.red)
                    }

                    // Metadata badges
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            nwBadge(title: "Entries", value: "\(history.count)")
                            nwBadge(title: "Principal", value: netPrincipal.abbreviated)
                            if let ath = allTimeHigh {
                                nwBadge(title: "ATH", value: ath.abbreviated, highlight: true)
                            }
                            if let athDate = allTimeHighDate {
                                nwBadge(
                                    title: "ATH Date",
                                    value: athDate.formatted(date: .abbreviated, time: .omitted)
                                )
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    if let updated = lastUpdated {
                        Text("Updated \(updated.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }

            Section {
                HStack(spacing: 16) {
                    SummaryCard(title: "Assets", amount: totalAssets, color: .green)
                    SummaryCard(title: "Liabilities", amount: totalLiabilities, color: .red)
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

            if history.count > 1 {
                Section("Trend") {
                    NetWorthChartSection(history: history, timePeriod: $chartTimePeriod)
                }

                Section {
                    NetWorthHistorySection(history: history, comparisonPeriod: $comparisonPeriod, netPrincipal: netPrincipal, customDate: customComparisonDate)
                }
            }
        }
        .navigationTitle("Net Worth")
        .navigationBarTitleDisplayMode(.inline)
        .listStyle(.plain)
    }
}

struct NetWorthChartSection: View {
    let history: [(date: Date, netWorth: Double)]
    var externalTimePeriod: Binding<ChartTimePeriod>?
    @State private var selectedDate: Date?
    @State private var internalTimePeriod: ChartTimePeriod = .all

    init(history: [(date: Date, netWorth: Double)], timePeriod: Binding<ChartTimePeriod>? = nil) {
        self.history = history
        self.externalTimePeriod = timePeriod
    }

    private var timePeriodBinding: Binding<ChartTimePeriod> {
        externalTimePeriod ?? $internalTimePeriod
    }

    private var timePeriod: ChartTimePeriod {
        externalTimePeriod?.wrappedValue ?? internalTimePeriod
    }

    private var filteredHistory: [(date: Date, netWorth: Double)] {
        timePeriod.filter(history)
    }

    private var netWorthTrendColor: Color {
        guard filteredHistory.count >= 2 else { return .green }
        return filteredHistory.last!.netWorth >= filteredHistory.first!.netWorth ? .green : .red
    }

    private var minValue: Double {
        let lo = filteredHistory.map { $0.netWorth }.min() ?? 0
        let hi = filteredHistory.map { $0.netWorth }.max() ?? 0
        if lo == hi { return lo - 100 }
        return lo - (hi - lo) * 0.05
    }

    private var maxValue: Double {
        let lo = filteredHistory.map { $0.netWorth }.min() ?? 0
        let hi = filteredHistory.map { $0.netWorth }.max() ?? 0
        if lo == hi { return hi + 100 }
        return hi + (hi - lo) * 0.05
    }

    private var selectedEntry: (date: Date, netWorth: Double)? {
        guard let selectedDate,
              let nearest = nearestDate(to: selectedDate, in: filteredHistory.map(\.date)) else { return nil }
        return filteredHistory.first(where: { $0.date == nearest })
    }

    var body: some View {
        VStack(spacing: 0) {
            ChartTimePeriodPicker(selected: timePeriodBinding)

            Chart {
                ForEach(filteredHistory, id: \.date) { entry in
                    AreaMark(
                        x: .value("Date", entry.date),
                        yStart: .value("Min", minValue),
                        yEnd: .value("Net Worth", entry.netWorth)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [netWorthTrendColor.opacity(0.20), netWorthTrendColor.opacity(0.01)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Date", entry.date),
                        y: .value("Net Worth", entry.netWorth)
                    )
                    .foregroundStyle(netWorthTrendColor)
                    .interpolationMethod(.catmullRom)

                    PointMark(
                        x: .value("Date", entry.date),
                        y: .value("Net Worth", entry.netWorth)
                    )
                    .foregroundStyle(pointColor(for: entry))
                    .symbolSize(30)
                }

                if let selectedEntry {
                    RuleMark(x: .value("Selected Date", selectedEntry.date))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(selectedEntry.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(selectedEntry.netWorth.formatted(.currency(code: "USD")))
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(8)
                            .background(Color(.systemBackground))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2), lineWidth: 1))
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
                            Text(d.formatted(.dateTime.month(.abbreviated).year(.twoDigits))).font(.caption2)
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
                                .onEnded { _ in selectedDate = nil }
                        )
                }
            }
        }
    }

    private func pointColor(for entry: (date: Date, netWorth: Double)) -> Color {
        guard let index = history.firstIndex(where: { $0.date == entry.date }) else {
            return .green
        }
        if index > 0 {
            return entry.netWorth - history[index - 1].netWorth >= 0 ? .green : .red
        }
        if history.count > 1 {
            return history[1].netWorth - entry.netWorth >= 0 ? .green : .red
        }
        return .green
    }
}

struct SummaryCard: View {
    let title: String
    let amount: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(amount.formatted(.currency(code: "USD")))
                .font(.headline)
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct NetWorthHistorySection: View {
    let history: [(date: Date, netWorth: Double)]
    @Binding var comparisonPeriod: ComparisonPeriod
    var netPrincipal: Double = 0
    var customDate: Date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Net Worth History")
                    .font(.headline)
                Spacer()
                Menu {
                    ForEach(ComparisonPeriod.netWorthComparisonCases, id: \.self) { period in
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
                        Text(comparisonPeriod.shortLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.indigo)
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

            VStack(spacing: 0) {
                ForEach(history.reversed(), id: \.date) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.subheadline)
                            if let change = changeFrom(entry: entry) {
                                Text(change.label)
                                    .font(.caption)
                                    .foregroundStyle(change.positive ? Color.green : Color.red)
                            }
                        }
                        Spacer()
                        Text(entry.netWorth.formatted(.currency(code: "USD")))
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(entry.netWorth >= 0 ? Color.primary : Color.red)
                    }
                    .padding()

                    if entry.date != history.reversed().last?.date {
                        Divider().padding(.leading)
                    }
                }
            }
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private func changeFrom(entry: (date: Date, netWorth: Double)) -> (label: String, positive: Bool)? {
        guard let idx = history.firstIndex(where: { $0.date == entry.date }) else { return nil }
        let current = entry.netWorth
        let sorted = history

        switch comparisonPeriod {
        case .previousEntry:
            guard idx > 0 else { return nil }
            return formattedChange(current: current, reference: sorted[idx - 1].netWorth)
        case .initialValue:
            guard idx > 0, let first = sorted.first else { return nil }
            return formattedChange(current: current, reference: first.netWorth)
        case .principal:
            guard netPrincipal != 0 else { return nil }
            return formattedChange(current: current, reference: netPrincipal)
        case .lastMonth:
            let refDate = Calendar.current.date(byAdding: .month, value: -1, to: entry.date)!
            guard let ref = sorted.last(where: { $0.date <= refDate })?.netWorth else { return nil }
            return formattedChange(current: current, reference: ref)
        case .lastQuarter:
            let refDate = Calendar.current.date(byAdding: .month, value: -3, to: entry.date)!
            guard let ref = sorted.last(where: { $0.date <= refDate })?.netWorth else { return nil }
            return formattedChange(current: current, reference: ref)
        case .ytd:
            let startOfYear = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: entry.date))!
            guard let ref = sorted.last(where: { $0.date <= startOfYear })?.netWorth else { return nil }
            return formattedChange(current: current, reference: ref)
        case .lastYear:
            let refDate = Calendar.current.date(byAdding: .year, value: -1, to: entry.date)!
            guard let ref = sorted.last(where: { $0.date <= refDate })?.netWorth else { return nil }
            return formattedChange(current: current, reference: ref)
        case .customDate:
            guard let ref = sorted.last(where: { $0.date <= customDate })?.netWorth else { return nil }
            return formattedChange(current: current, reference: ref)
        }
    }

    private func formattedChange(current: Double, reference: Double) -> (label: String, positive: Bool) {
        let diff = current - reference
        let pct = reference != 0 ? (diff / reference) * 100 : 0
        let sign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(pct)))%)",
            positive: diff >= 0
        )
    }
}

struct EmptyDashboardPrompt: View {
    var body: some View {
        ContentUnavailableView(
            "No Accounts",
            systemImage: "creditcard",
            description: Text("Tap + to add your first account.")
        )
    }
}

// MARK: - Shared Chart Time Period Picker

struct ChartTimePeriodPicker: View {
    @Binding var selected: ChartTimePeriod

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ChartTimePeriod.allCases, id: \.self) { period in
                Button {
                    selected = period
                } label: {
                    Text(period.shortLabel)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(selected == period ? Color.indigo : Color.clear)
                        .foregroundStyle(selected == period ? Color.white : Color.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(Capsule())
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

extension Double {
    var abbreviated: String {
        let absVal = abs(self)
        let sign = self < 0 ? "-" : ""
        switch absVal {
        case 1_000_000...: return "\(sign)$\(String(format: "%.1fM", absVal / 1_000_000))"
        case 1_000...:     return "\(sign)$\(String(format: "%.0fK", absVal / 1_000))"
        default:           return "\(sign)$\(String(format: "%.0f", absVal))"
        }
    }
}
