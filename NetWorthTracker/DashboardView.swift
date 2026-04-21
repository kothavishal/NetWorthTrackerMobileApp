import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var accounts: [Account]

    @State private var showingAddSheet = false
    @State private var accountToEdit: Account? = nil
    @State private var showingExporter = false
    @State private var showingImporter = false
    @State private var showingShareSheet = false
    @State private var shareURL: URL?
    @State private var exportDocument = AccountsCSVDocument(text: "")
    @State private var transferStatusMessage = ""
    @State private var showingTransferStatus = false
    @State private var sortOption: AccountSortOption = .valueHighToLow
    @State private var accountComparisonPeriod: ComparisonPeriod = .previousEntry
    @State private var netWorthComparisonPeriod: ComparisonPeriod = .previousEntry

    private var totalAssets: Double {
        accounts.filter { $0.category.isAsset }.reduce(0) { $0 + $1.balance }
    }

    private var totalLiabilities: Double {
        accounts.filter { !$0.category.isAsset }.reduce(0) { $0 + $1.balance }
    }

    private var netWorth: Double {
        totalAssets - totalLiabilities
    }

    private var netWorthHistory: [(date: Date, netWorth: Double)] {
        let allDates = Set(accounts.flatMap { $0.snapshots.map { Calendar.current.startOfDay(for: $0.date) } })
            .sorted()

        return allDates.map { date in
            let currentNetWorth = accounts.reduce(0.0) { total, account in
                let relevantBalance = account.sortedSnapshots
                    .filter { Calendar.current.startOfDay(for: $0.date) <= date }
                    .last?.balance ?? 0
                return total + (account.category.isAsset ? relevantBalance : -relevantBalance)
            }

            return (date: date, netWorth: currentNetWorth)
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

    private var netWorthChangeSummary: (label: String, positive: Bool)? {
        guard let currentEntry = netWorthHistory.last else { return nil }
        return netWorthChange(for: currentEntry)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 16) {
                        NetWorthHeroCard(
                            netWorth: netWorth,
                            totalAssets: totalAssets,
                            totalLiabilities: totalLiabilities,
                            changeSummary: netWorthChangeSummary
                        )
                        
                        HStack(spacing: 16) {
                            SummaryCard(title: "Assets", amount: totalAssets, color: .green)
                            SummaryCard(title: "Liabilities", amount: totalLiabilities, color: .red)
                        }

                        if netWorthHistory.count > 1 {
                            NetWorthChartSection(history: netWorthHistory)
                        }

                        DashboardControlsRow(
                            sortOption: $sortOption,
                            accountComparisonPeriod: $accountComparisonPeriod,
                            netWorthComparisonPeriod: $netWorthComparisonPeriod,
                            onShare: prepareShareFile,
                            onExport: {
                                exportDocument = AccountsCSVDocument(text: AccountsCSVCodec.export(accounts: accounts))
                                showingExporter = true
                            },
                            onImport: {
                                showingImporter = true
                            }
                        )
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                Section("Net Worth") {
                    NavigationLink {
                        NetWorthDetailView(
                            netWorth: netWorth,
                            totalAssets: totalAssets,
                            totalLiabilities: totalLiabilities,
                            history: netWorthHistory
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

                Section("Accounts") {
                    if sortedAccounts.isEmpty {
                        EmptyDashboardPrompt()
                    } else {
                        ForEach(sortedAccounts) { account in
                            NavigationLink(destination: AccountDetailView(account: account)) {
                                AccountRow(
                                    account: account,
                                    changeSummary: changeSummary(for: account)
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
            .navigationTitle("Dashboard")
            .listStyle(.insetGrouped)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                AccountFormView()
            }
            .sheet(item: $accountToEdit) { account in
                AccountFormView(account: account)
            }
            .sheet(isPresented: $showingShareSheet) {
                if let shareURL {
                    ShareSheet(activityItems: [shareURL])
                }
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

    private func prepareShareFile() {
        do {
            shareURL = try AccountsCSVCodec.exportFileURL(accounts: accounts)
            showingShareSheet = true
        } catch {
            transferStatusMessage = error.localizedDescription
            showingTransferStatus = true
        }
    }

    private func changeSummary(for account: Account) -> (label: String, positive: Bool)? {
        guard let metric = changeMetric(for: account) else { return nil }
        let sign = metric.changeValue >= 0 ? "+" : ""
        return (
            label: "\(sign)\(metric.changeValue.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", abs(metric.percentValue)))%)",
            positive: metric.positive
        )
    }

    private func sortMetric(for account: Account) -> (changeValue: Double, percentValue: Double) {
        guard let metric = changeMetric(for: account) else {
            return (changeValue: -.infinity, percentValue: -.infinity)
        }

        return (changeValue: metric.changeValue, percentValue: metric.percentValue)
    }

    private func changeMetric(for account: Account) -> (changeValue: Double, percentValue: Double, positive: Bool)? {
        guard let currentSnapshot = account.sortedSnapshots.last else { return nil }

        let reference: Double?
        switch accountComparisonPeriod {
        case .principal:
            reference = account.principal == 0 ? nil : account.principal
        default:
            reference = accountComparisonPeriod.referenceBalance(for: currentSnapshot, in: account.sortedSnapshots)
        }

        guard let reference else { return nil }

        let rawDiff = currentSnapshot.balance - reference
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

    private func netWorthChange(for entry: (date: Date, netWorth: Double)) -> (label: String, positive: Bool)? {
        guard let idx = netWorthHistory.firstIndex(where: { $0.date == entry.date }) else { return nil }
        let current = entry.netWorth

        let reference: Double?
        switch netWorthComparisonPeriod {
        case .previousEntry:
            reference = idx > 0 ? netWorthHistory[idx - 1].netWorth : nil
        case .initialValue:
            reference = idx > 0 ? netWorthHistory.first?.netWorth : nil
        case .principal:
            reference = nil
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
        .background(Color.white)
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
        .padding(.vertical, 24)
        .background(Color.white)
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
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.55),
                                Color.white.opacity(0.18),
                                Color.indigo.opacity(0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)

                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.9),
                                Color.white.opacity(0.35),
                                Color.indigo.opacity(0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )

                VStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.55),
                                    Color.white.opacity(0.08)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: 22)
                        .blur(radius: 2)
                    Spacer()
                }
                .padding(1)
            }
            .shadow(color: Color.black.opacity(0.08), radius: 12, y: 6)
            .shadow(color: Color.white.opacity(0.4), radius: 1, y: -1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct DashboardControlsRow: View {
    @Binding var sortOption: AccountSortOption
    @Binding var accountComparisonPeriod: ComparisonPeriod
    @Binding var netWorthComparisonPeriod: ComparisonPeriod
    let onShare: () -> Void
    let onExport: () -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Controls")
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Menu {
                        Picker("Net Worth Compare", selection: $netWorthComparisonPeriod) {
                            ForEach(ComparisonPeriod.dashboardComparisonCases, id: \.self) { period in
                                Text(period.rawValue).tag(period)
                            }
                        }
                    } label: {
                        controlChip("NW Compare", systemImage: "chart.xyaxis.line")
                    }

                    Menu {
                        Picker("Account Compare", selection: $accountComparisonPeriod) {
                            ForEach(ComparisonPeriod.accountComparisonCases, id: \.self) { period in
                                Text(period.rawValue).tag(period)
                            }
                        }
                    } label: {
                        controlChip("Acct Compare", systemImage: "chart.line.uptrend.xyaxis")
                    }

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

    @State private var comparisonPeriod: ComparisonPeriod = .previousEntry

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Text("Total Net Worth")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(netWorth.formatted(.currency(code: "USD")))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(netWorth >= 0 ? Color.primary : Color.red)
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
                    NetWorthChartSection(history: history)
                }

                Section {
                    NetWorthHistorySection(history: history, comparisonPeriod: $comparisonPeriod)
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
    @State private var selectedDate: Date?

    private var minValue: Double {
        (history.map { $0.netWorth }.min() ?? 0) * 0.95
    }

    private var maxValue: Double {
        (history.map { $0.netWorth }.max() ?? 0) * 1.05
    }

    private var selectedEntry: (date: Date, netWorth: Double)? {
        guard let selectedDate,
              let nearest = nearestDate(to: selectedDate, in: history.map(\.date)) else { return nil }
        return history.first(where: { $0.date == nearest })
    }

    var body: some View {
        Chart {
            ForEach(history, id: \.date) { entry in
                AreaMark(
                    x: .value("Date", entry.date),
                    yStart: .value("Min", minValue),
                    yEnd: .value("Net Worth", entry.netWorth)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.indigo.opacity(0.12), Color.indigo.opacity(0.01)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)

                LineMark(
                    x: .value("Date", entry.date),
                    y: .value("Net Worth", entry.netWorth)
                )
                .foregroundStyle(Color.indigo)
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

    private func pointColor(for entry: (date: Date, netWorth: Double)) -> Color {
        guard let index = history.firstIndex(where: { $0.date == entry.date }) else {
            return .green
        }

        if index > 0 {
            let diff = entry.netWorth - history[index - 1].netWorth
            return diff >= 0 ? .green : .red
        }

        if history.count > 1 {
            let diff = history[1].netWorth - entry.netWorth
            return diff >= 0 ? .green : .red
        }

        return .green
    }
}

struct SummaryCard: View {
    let title: String
    let amount: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(amount.formatted(.currency(code: "USD")))
                .font(.headline)
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct NetWorthHistorySection: View {
    let history: [(date: Date, netWorth: Double)]
    @Binding var comparisonPeriod: ComparisonPeriod

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Net Worth History")
                    .font(.headline)
                Spacer()
                Picker("Compare", selection: $comparisonPeriod) {
                    ForEach(ComparisonPeriod.dashboardComparisonCases, id: \.self) { period in
                        Text(period.rawValue).tag(period)
                    }
                }
                .pickerStyle(.menu)
                .font(.caption)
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
            .background(Color.white)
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
            return nil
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
