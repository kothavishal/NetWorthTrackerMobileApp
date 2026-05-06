import SwiftUI
import SwiftData
import Charts

/// Symmetric rent-vs-buy comparison.
///
/// For each period between snapshots:
///   - homeCost = mortgage payment + extra principal + HELOC interest
///                + property tax + other costs (distributed by month count)
///   - rentCost = monthlyRent × months
///   - If homeCost > rentCost: renter has a surplus → invested in benchmark
///   - If rentCost > homeCost: owner has a surplus → invested in benchmark
///                            (or held as cash if toggle is off)
///
/// Home wealth = home equity + owner-side benchmark portfolio (or cash bucket)
/// Rent wealth = rent-side benchmark portfolio (seeded with down payment)
///
/// Rent is persisted per-asset in UserDefaults under "equityRent.<id>"
struct RentVsBuyInsightsView: View {
    let asset: Account
    let liabilities: [Account]

    @EnvironmentObject var storeManager: StoreManager

    // Inputs
    @State private var monthlyRent: Double = 0
    @State private var selectedBenchmark: Benchmark = .sp500
    @State private var timePeriod: ChartTimePeriod = .all

    // Toggles
    @State private var applyTax = false
    @State private var taxRate: Double = 0.20
    @State private var investOwnerSurplus = true   // when rent > home cost

    // UI state
    @State private var rentInputText: String = ""
    @State private var showingRentEditor = false
    @State private var taxRateInputText: String = ""
    @State private var showingTaxEditor = false
    @State private var showingPaywall = false
    @State private var showingAssumptions = false
    @State private var selectedChartDate: Date? = nil

    // Cached data
    @State private var cachedEquityHistory: [(date: Date, equity: Double)] = []
    @State private var rentBenchmarkData: [(date: Date, value: Double)] = []
    @State private var ownerBenchmarkData: [(date: Date, value: Double)] = []
    @State private var loading = false
    @State private var errorText: String? = nil

    // MARK: - Storage keys

    private var rentStorageKey: String { "equityRent.\(asset.id.uuidString)" }
    private var taxEnabledKey: String { "equityTaxOn.\(asset.id.uuidString)" }
    private var taxRateKey: String { "equityTaxRate.\(asset.id.uuidString)" }
    private var investSurplusKey: String { "equityInvestSurplus.\(asset.id.uuidString)" }

    private func loadSavedSettings() {
        monthlyRent = UserDefaults.standard.double(forKey: rentStorageKey)
        applyTax = UserDefaults.standard.bool(forKey: taxEnabledKey)
        let savedTaxRate = UserDefaults.standard.double(forKey: taxRateKey)
        taxRate = savedTaxRate > 0 ? savedTaxRate : 0.20
        // Default to true if not set
        if UserDefaults.standard.object(forKey: investSurplusKey) == nil {
            investOwnerSurplus = true
        } else {
            investOwnerSurplus = UserDefaults.standard.bool(forKey: investSurplusKey)
        }
    }

    private func saveRent(_ value: Double) {
        UserDefaults.standard.set(value, forKey: rentStorageKey)
        monthlyRent = value
    }

    private func saveTaxSettings() {
        UserDefaults.standard.set(applyTax, forKey: taxEnabledKey)
        UserDefaults.standard.set(taxRate, forKey: taxRateKey)
    }

    private func saveInvestSurplusSetting() {
        UserDefaults.standard.set(investOwnerSurplus, forKey: investSurplusKey)
    }

    // MARK: - Equity history

    private var filteredEquity: [(date: Date, equity: Double)] {
        if timePeriod == .prev {
            return Array(cachedEquityHistory.suffix(2))
        }
        guard let start = timePeriod.startDate else { return cachedEquityHistory }
        return cachedEquityHistory.filter { $0.date >= start }
    }

    private var currentEquity: Double { cachedEquityHistory.last?.equity ?? 0 }

    // MARK: - Home cost contributions

    /// Raw home-cost cash flows at their real dates.
    /// Mortgage payment + extra principal + HELOC interest + property tax
    /// + other costs (insurance/HOA/maintenance).
    private var homeCostContributions: [(date: Date, amount: Double)] {
        guard let startDate = filteredEquity.first?.date,
              let endDate = filteredEquity.last?.date else { return [] }
        let cal = Calendar.current

        func inRange(_ d: Date) -> Bool {
            let day = cal.startOfDay(for: d)
            return day >= startDate && day <= endDate
        }

        var all: [(date: Date, amount: Double)] = []

        for liability in liabilities {
            let sorted = liability.sortedSnapshots
            guard sorted.count >= 2 else { continue }

            if liability.category == .heloc {
                for s in sorted where s.payment > 0 && inRange(s.date) {
                    all.append((date: s.date, amount: s.payment))
                }
            } else {
                let hasExplicit = sorted.contains { $0.payment > 0 || $0.extraPrincipal > 0 }
                if hasExplicit {
                    for s in sorted where (s.payment > 0 || s.extraPrincipal > 0) && inRange(s.date) {
                        all.append((date: s.date, amount: s.payment + s.extraPrincipal))
                    }
                } else {
                    for i in 1..<sorted.count {
                        let prev = sorted[i - 1]
                        let curr = sorted[i]
                        let paydown = prev.balance - curr.balance
                        if paydown > 0, inRange(curr.date) {
                            all.append((date: curr.date, amount: paydown))
                        }
                    }
                }
            }
        }

        for s in asset.sortedSnapshots where inRange(s.date) {
            if s.propertyTax > 0 {
                all.append((date: s.date, amount: s.propertyTax))
            }
            if s.otherCosts > 0 {
                all.append((date: s.date, amount: s.otherCosts))
            }
        }

        return all.sorted { $0.date < $1.date }
    }

    private var totalHomeOutlay: Double {
        asset.principal + homeCostContributions.reduce(0) { $0 + $1.amount }
    }

    /// Estimated rent for the period.
    /// - Primary home: user-entered monthly rent × months.
    /// - Investment property: actual rent received, summed from snapshots.
    private var totalRentEstimated: Double {
        if asset.collectsRentReceived {
            guard let start = filteredEquity.first?.date,
                  let end = filteredEquity.last?.date else { return 0 }
            let cal = Calendar.current
            return asset.sortedSnapshots
                .filter {
                    let d = cal.startOfDay(for: $0.date)
                    return d >= start && d <= end
                }
                .reduce(0) { $0 + $1.rentReceived }
        }
        guard monthlyRent > 0,
              let start = filteredEquity.first?.date,
              let end = filteredEquity.last?.date else { return 0 }
        let months = monthsBetween(start, end)
        return monthlyRent * Double(max(months, 1))
    }

    // MARK: - Split contribution streams (symmetric model)

    /// For each period, compute both:
    ///   - rentStream: net home cost minus rent for the period, when positive
    ///                 (alt-investor side invests this diff)
    ///   - ownerStream: rent minus net home cost for the period, when positive
    ///                 (owner has surplus to invest / hold as cash)
    ///
    /// Investment property: aggregates by MONTH so a $3K mortgage + $3.5K rent
    /// in the same month nets to $500 income, not $3K cost AND $3.5K income.
    private func splitContributions() -> (rent: [(date: Date, amount: Double)],
                                          owner: [(date: Date, amount: Double)]) {
        let isInvestment = asset.collectsRentReceived

        if isInvestment {
            let cal = Calendar.current
            // Group home costs by year-month
            var costsByMonth: [DateComponents: Double] = [:]
            for entry in homeCostContributions {
                let ym = cal.dateComponents([.year, .month], from: entry.date)
                costsByMonth[ym, default: 0] += entry.amount
            }
            // Group rent received by year-month from asset snapshots
            guard let startDate = filteredEquity.first?.date,
                  let endDate = filteredEquity.last?.date else {
                return (rent: [], owner: [])
            }
            var rentByMonth: [DateComponents: Double] = [:]
            var repDateByMonth: [DateComponents: Date] = [:]
            for s in asset.sortedSnapshots {
                let day = cal.startOfDay(for: s.date)
                guard day >= startDate, day <= endDate else { continue }
                let ym = cal.dateComponents([.year, .month], from: s.date)
                if s.rentReceived > 0 {
                    rentByMonth[ym, default: 0] += s.rentReceived
                }
                // Keep earliest snapshot date as representative for the month
                if let existing = repDateByMonth[ym] {
                    if s.date < existing { repDateByMonth[ym] = s.date }
                } else {
                    repDateByMonth[ym] = s.date
                }
            }
            // Ensure home-cost dates also contribute representative dates
            for entry in homeCostContributions {
                let ym = cal.dateComponents([.year, .month], from: entry.date)
                if let existing = repDateByMonth[ym] {
                    if entry.date < existing { repDateByMonth[ym] = entry.date }
                } else {
                    repDateByMonth[ym] = entry.date
                }
            }

            // Union of months touched
            let allMonths = Set(costsByMonth.keys).union(rentByMonth.keys)
            var rentStream: [(date: Date, amount: Double)] = []
            var ownerStream: [(date: Date, amount: Double)] = []

            for ym in allMonths {
                let cost = costsByMonth[ym] ?? 0
                let rent = rentByMonth[ym] ?? 0
                let net = cost - rent
                guard let date = repDateByMonth[ym] else { continue }
                if net > 0 {
                    rentStream.append((date: date, amount: net))
                } else if net < 0 {
                    ownerStream.append((date: date, amount: -net))
                }
            }
            rentStream.sort { $0.date < $1.date }
            ownerStream.sort { $0.date < $1.date }
            return (rent: rentStream, owner: ownerStream)
        }

        // Primary home: uniform monthly rent × months between events
        guard monthlyRent > 0 else {
            return (rent: homeCostContributions, owner: [])
        }

        let calendar = Calendar.current
        var prevDate = filteredEquity.first?.date ?? homeCostContributions.first?.date
        var rentStream: [(date: Date, amount: Double)] = []
        var ownerStream: [(date: Date, amount: Double)] = []

        for entry in homeCostContributions {
            let startDate = prevDate ?? entry.date
            let months = monthsBetween(startDate, entry.date, calendar: calendar)
            let rentForPeriod = monthlyRent * Double(max(months, 1))
            let diff = entry.amount - rentForPeriod
            if diff > 0 {
                rentStream.append((date: entry.date, amount: diff))
            } else if diff < 0 {
                ownerStream.append((date: entry.date, amount: -diff))
            }
            prevDate = entry.date
        }
        return (rent: rentStream, owner: ownerStream)
    }

    private var rentSideContributions: [(date: Date, amount: Double)] {
        splitContributions().rent
    }

    private var ownerSideContributions: [(date: Date, amount: Double)] {
        splitContributions().owner
    }

    /// Total cash the renter invests (down payment + positive surpluses)
    private var rentSideInvested: Double {
        asset.principal + rentSideContributions.reduce(0) { $0 + $1.amount }
    }

    /// Total cash the owner "saves" from having lower home costs than rent
    private var ownerSideSurplus: Double {
        ownerSideContributions.reduce(0) { $0 + $1.amount }
    }

    private func monthsBetween(_ from: Date, _ to: Date,
                               calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.month], from: from, to: to)
        return max(comps.month ?? 1, 1)
    }

    // MARK: - Benchmark portfolio values

    /// Rent side: down payment + renter surpluses → grown in benchmark
    private var rentBenchmarkValue: Double {
        rentBenchmarkData.last?.value ?? 0
    }

    /// Owner side: owner surpluses → grown in benchmark (if toggle on)
    ///             or held flat as cash (if toggle off)
    private var ownerSideValue: Double {
        if investOwnerSurplus {
            return ownerBenchmarkData.last?.value ?? 0
        } else {
            return ownerSideSurplus
        }
    }

    /// Total rent-path wealth at end (what the renter would have today)
    private var rentWealth: Double {
        applyTaxIfNeeded(value: rentBenchmarkValue, basis: rentSideInvested)
    }

    /// Total home-path wealth at end (home equity + owner's side investment/cash)
    private var homeWealth: Double {
        let taxedOwner = taxedOwnerSideValue(ownerSideValue)
        return currentEquity + taxedOwner
    }

    /// Apply tax to the gains portion of an investment value.
    /// Only applies to S&P growth (the `investOwnerSurplus` branch with growth).
    /// Cash-bucket mode doesn't have gains to tax.
    /// Used for the renter's S&P path (gains-only tax).
    private func applyTaxIfNeeded(value: Double, basis: Double) -> Double {
        guard applyTax, taxRate > 0 else { return value }
        let gain = max(value - basis, 0)
        return value - (gain * taxRate)
    }

    /// Owner-side tax for investment properties. Rental income is ordinary
    /// income and is taxed regardless of what's done with it:
    ///   - Kept as cash: taxed on the income amount (value == basis)
    ///   - Invested and grew: taxed on the higher current value
    ///   - Invested and fell: still taxed on the original income amount,
    ///                        because losses on the investment don't retroactively
    ///                        reduce rental-income tax
    /// Tax base = max(currentValue, originalIncome)
    ///
    /// For primary homes, there's no rental income on the owner side, so this
    /// falls through to the standard gains-only tax.
    private func taxedOwnerSideValue(_ value: Double) -> Double {
        guard applyTax, taxRate > 0 else { return value }
        if asset.collectsRentReceived {
            let taxableBase = max(value, ownerSideSurplus)
            return value - (taxableBase * taxRate)
        } else {
            // Primary home: tax only the gains on the invested surplus
            return applyTaxIfNeeded(value: value, basis: ownerSideSurplus)
        }
    }

    // MARK: - Change labels (home vs rent on their respective bases)

    /// Home wealth change — tracked against the owner's actual cash out
    /// (down payment + home costs). This is "what did I get for what I put in."
    private var homeWealthChange: (label: String, positive: Bool)? {
        let invested = totalHomeOutlay
        guard invested > 0 else { return nil }
        let diff = homeWealth - invested
        let pct = (diff / invested) * 100
        let sign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%)",
            positive: diff >= 0
        )
    }

    /// Rent wealth change — tracked against the renter's actual cash invested
    /// (down payment + rent surpluses put in market).
    /// Note: total out of pocket for renter also includes rent itself,
    /// but rent is a consumption expense, not an investment — we compare
    /// against what was actually invested in markets.
    private var rentWealthChange: (label: String, positive: Bool)? {
        let invested = rentSideInvested
        guard invested > 0 else { return nil }
        let diff = rentWealth - invested
        let pct = (diff / invested) * 100
        let sign = diff >= 0 ? "+" : ""
        return (
            label: "\(sign)\(diff.formatted(.currency(code: "USD"))) (\(sign)\(String(format: "%.1f", pct))%)",
            positive: diff >= 0
        )
    }

    // MARK: - Verdict

    private var buyVsRentDelta: Double { homeWealth - rentWealth }

    private var headlineVerdict: (label: String, color: Color) {
        if !loading, rentBenchmarkData.isEmpty, !asset.collectsRentReceived, monthlyRent <= 0 {
            return ("Enter your rent estimate to compare", .secondary)
        }
        let altName = asset.collectsRentReceived ? "skipping + \(selectedBenchmark.displayName)" : "renting + \(selectedBenchmark.displayName)"
        if abs(buyVsRentDelta) < 1 {
            return ("Even trade — both paths produced about the same wealth", .secondary)
        }
        if buyVsRentDelta > 0 {
            return ("Buying built \(buyVsRentDelta.formatted(.currency(code: "USD"))) more wealth than \(altName)",
                    .green)
        } else {
            return ("\(altName.capitalized) would have built \(abs(buyVsRentDelta).formatted(.currency(code: "USD"))) more wealth",
                    .orange)
        }
    }

    // MARK: - Benchmark Loading

    private func loadBenchmarkData() {
        let isInvestment = asset.collectsRentReceived
        // Primary home needs a rent estimate; investment property needs any
        // snapshot data (rent received + costs from the snapshots).
        guard isInvestment || monthlyRent > 0,
              let startDate = filteredEquity.first?.date,
              let endDate = filteredEquity.last?.date else {
            rentBenchmarkData = []
            ownerBenchmarkData = []
            return
        }
        let benchmark = selectedBenchmark
        let splits = splitContributions()
        let rentInitial = asset.principal
        let rentContribs = splits.rent
        let ownerContribs = splits.owner
        let shouldFetchOwner = investOwnerSurplus && !ownerContribs.isEmpty

        loading = true
        errorText = nil
        Task {
            var rentResult: [(date: Date, value: Double)] = []
            var ownerResult: [(date: Date, value: Double)] = []
            var err: String? = nil
            do {
                rentResult = try await BenchmarkService.shared.growthValuesWithContributions(
                    for: benchmark,
                    initialAmount: rentInitial,
                    contributions: rentContribs,
                    from: startDate,
                    to: endDate
                )
            } catch {
                err = error.localizedDescription
            }

            if shouldFetchOwner {
                do {
                    ownerResult = try await BenchmarkService.shared.growthValuesWithContributions(
                        for: benchmark,
                        initialAmount: 0,
                        contributions: ownerContribs,
                        from: startDate,
                        to: endDate
                    )
                } catch {
                    if err == nil { err = error.localizedDescription }
                }
            }

            await MainActor.run {
                rentBenchmarkData = rentResult
                ownerBenchmarkData = ownerResult
                errorText = err
                loading = false
            }
        }
    }

    // MARK: - Chart composite series

    /// Rent-side wealth timeline. First data point forced to down payment.
    private var rentWealthSeries: [(date: Date, value: Double)] {
        var out = rentBenchmarkData.map { entry in
            (date: entry.date, value: applyTaxIfNeeded(value: entry.value, basis: rentSideInvested))
        }
        if asset.principal > 0, !out.isEmpty {
            out[0] = (date: out[0].date, value: asset.principal)
        }
        return out
    }

    /// Home wealth timeline = equity + owner-side value at each date.
    /// The first data point is forced to match the down payment so both lines
    /// start at the same baseline (apples-to-apples comparison).
    private var homeWealthSeries: [(date: Date, value: Double)] {
        let eqPoints = filteredEquity
        guard !eqPoints.isEmpty else { return [] }

        // Pre-compute cumulative owner cash (if toggle off) as a running total
        var ownerRunningCash: [Date: Double] = [:]
        if !investOwnerSurplus {
            var running = 0.0
            let sortedContribs = ownerSideContributions.sorted { $0.date < $1.date }
            for c in sortedContribs {
                running += c.amount
                ownerRunningCash[Calendar.current.startOfDay(for: c.date)] = running
            }
        }

        var out: [(date: Date, value: Double)] = eqPoints.map { eq in
            let ownerValRaw: Double
            if investOwnerSurplus {
                let matching = ownerBenchmarkData.last(where: {
                    Calendar.current.startOfDay(for: $0.date) <= Calendar.current.startOfDay(for: eq.date)
                })
                ownerValRaw = matching?.value ?? 0
            } else {
                let day = Calendar.current.startOfDay(for: eq.date)
                let priorDates = ownerRunningCash.keys.filter { $0 <= day }.sorted()
                ownerValRaw = priorDates.last.flatMap { ownerRunningCash[$0] } ?? 0
            }
            // Apply tax using the owner-side rule (rental-income model for
            // investment properties, gains-only for primary homes)
            let ownerVal = taxedOwnerSideValue(ownerValRaw)
            return (date: eq.date, value: eq.equity + ownerVal)
        }

        // Align the first point with the down payment so both lines start
        // from the same baseline
        if asset.principal > 0, !out.isEmpty {
            out[0] = (date: out[0].date, value: asset.principal)
        }

        return out
    }

    // MARK: - Chart axis range

    private var chartMin: Double {
        let all = homeWealthSeries.map(\.value) + rentWealthSeries.map(\.value)
        let lo = all.min() ?? 0
        let hi = all.max() ?? 0
        if lo == hi { return lo - 100 }
        return lo - (hi - lo) * 0.05
    }

    private var chartMax: Double {
        let all = homeWealthSeries.map(\.value) + rentWealthSeries.map(\.value)
        let lo = all.min() ?? 0
        let hi = all.max() ?? 0
        if lo == hi { return hi + 100 }
        return hi + (hi - lo) * 0.05
    }

    // MARK: - Body

    var body: some View {
        List {
            verdictSection
            outlaySection
            if asset.collectsRentReceived || monthlyRent > 0 {
                rentAlternativeSection
                modelConfigSection
                chartSection
            } else {
                setupRentSection
            }
            assumptionsSection
        }
        .listStyle(.plain)
        .navigationTitle("Property vs Market")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if cachedEquityHistory.isEmpty {
                cachedEquityHistory = asset.equityHistory(liabilities: liabilities)
            }
            loadSavedSettings()
            if monthlyRent > 0 || asset.collectsRentReceived {
                loadBenchmarkData()
            }
        }
        .onChange(of: timePeriod) { _, _ in
            if monthlyRent > 0 || asset.collectsRentReceived { loadBenchmarkData() }
        }
        .onChange(of: selectedBenchmark) { _, _ in
            if monthlyRent > 0 || asset.collectsRentReceived { loadBenchmarkData() }
        }
        .onChange(of: investOwnerSurplus) { _, _ in
            saveInvestSurplusSetting()
            if monthlyRent > 0 || asset.collectsRentReceived { loadBenchmarkData() }
        }
        .alert("Monthly rent estimate", isPresented: $showingRentEditor) {
            TextField("e.g. 2500", text: $rentInputText)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) { rentInputText = "" }
            Button("Save") {
                if let rent = Double(rentInputText), rent > 0 {
                    saveRent(rent)
                    loadBenchmarkData()
                }
                rentInputText = ""
            }
        } message: {
            Text("Rent for an equivalent home each month. We assume it's flat (no rent inflation) over the comparison period.")
        }
        .alert("Tax rate (%)", isPresented: $showingTaxEditor) {
            TextField("e.g. 20", text: $taxRateInputText)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) { taxRateInputText = "" }
            Button("Save") {
                if let pct = Double(taxRateInputText), pct >= 0, pct < 100 {
                    taxRate = pct / 100
                    saveTaxSettings()
                }
                taxRateInputText = ""
            }
        } message: {
            Text("Your overall effective tax rate on investment gains. A common rough estimate is 15–25% for long-term gains including state tax.")
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallView()
        }
    }

    // MARK: - Sections

    private var verdictSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(asset.category.emoji) \(asset.name)")
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Property wealth")
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(homeWealth.formatted(.currency(code: "USD")))
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.green)
                        if ownerSideSurplus > 0 {
                            Text("equity + \(ownerSideValue.abbreviated) surplus")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let change = homeWealthChange {
                            Text(change.label)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(change.positive ? Color.green : Color.red)
                        }
                    }
                    Spacer()
                    if (monthlyRent > 0 || asset.collectsRentReceived) && !rentBenchmarkData.isEmpty {
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 3) {
                                Text("\(selectedBenchmark.displayName) instead")
                                    .font(.caption2).foregroundStyle(.secondary)
                                if applyTax {
                                    Text("(after tax)")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Text(rentWealth.formatted(.currency(code: "USD")))
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.indigo)
                            if let change = rentWealthChange {
                                Text(change.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(change.positive ? Color.green : Color.red)
                            }
                        }
                    }
                }

                if (monthlyRent > 0 || asset.collectsRentReceived) && !rentBenchmarkData.isEmpty {
                    Text(headlineVerdict.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(headlineVerdict.color)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 8)
        }
        .listRowSeparator(.hidden)
    }

    private var setupRentSection: some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: "house.lodge")
                    .font(.system(size: 40))
                    .foregroundStyle(.indigo.opacity(0.8))
                Text("Set a monthly rent estimate")
                    .font(.headline)
                Text("What would rent be for an equivalent home? We'll compare your home's performance against renting and investing in the market.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    rentInputText = ""
                    showingRentEditor = true
                } label: {
                    Text("Set Monthly Rent")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Color.indigo)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
        .listRowSeparator(.hidden)
    }

    private var outlaySection: some View {
        Section {
            VStack(spacing: 0) {
                Divider()
                VStack(spacing: 10) {
                    rowHeader("Your cash outlay as owner")
                    outlayRow(label: asset.category.principalLabel,
                              value: asset.principal)
                    let homeCostsTotal = homeCostContributions.reduce(0) { $0 + $1.amount }
                    if homeCostsTotal > 0 {
                        outlayRow(label: "Monthly costs (mortgage, interest, taxes, other)",
                                  value: homeCostsTotal)
                    }
                    if asset.collectsRentReceived && totalRentEstimated > 0 {
                        outlayRow(label: "Rent received",
                                  value: -totalRentEstimated,
                                  valueColor: .green)
                    }
                    Divider()
                    let netCashOut = homeCostsTotal - (asset.collectsRentReceived ? totalRentEstimated : 0)
                    // For investment properties: when rental income > expenses, cash
                    // flow is positive and "out of pocket" beyond the initial down
                    // payment is effectively zero. The positive cash flow is shown
                    // in the next section as cash the home is generating.
                    if asset.collectsRentReceived && netCashOut < 0 {
                        outlayRow(label: "Total out of pocket",
                                  value: asset.principal,
                                  emphasized: true)
                    } else {
                        outlayRow(label: "Total out of pocket",
                                  value: asset.principal + max(netCashOut, 0),
                                  emphasized: true)
                    }
                }
                .padding(.vertical, 12)
                Divider()
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .padding(.horizontal, 16)
        }
    }

    private var rentAlternativeSection: some View {
        Section {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    HStack {
                        Text(asset.collectsRentReceived
                             ? "Home cash flow"
                             : "If you'd rented instead")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !asset.collectsRentReceived {
                            Button {
                                rentInputText = String(Int(monthlyRent))
                                showingRentEditor = true
                            } label: {
                                Text("Edit rent")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.indigo)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if asset.collectsRentReceived {
                        let rentSurplus = rentSideContributions.reduce(0) { $0 + $1.amount }
                        let ownerSurplus = ownerSideSurplus
                        if ownerSurplus > 0 {
                            // Net positive cash flow — home generates cash
                            outlayRow(label: "Extra cash home generated (rent − costs)",
                                      value: ownerSurplus,
                                      emphasized: true,
                                      valueColor: .green)
                            Text(investOwnerSurplus
                                 ? "Invested in \(selectedBenchmark.displayName) — included in your buying wealth."
                                 : "Held as cash — no growth. Toggle below to invest it.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else if rentSurplus > 0 {
                            // Net negative cash flow — you're paying extra each month
                            outlayRow(label: "Net out of pocket beyond down payment (costs − rent)",
                                      value: rentSurplus,
                                      emphasized: true,
                                      valueColor: .orange)
                            Text("This amount is what the alternative path invests in \(selectedBenchmark.displayName) along with the down payment.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Break-even — rent exactly covered your costs.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        outlayRow(label: "Rent @ \(monthlyRent.formatted(.currency(code: "USD")))/mo × \(monthsBetween(filteredEquity.first?.date ?? Date(), filteredEquity.last?.date ?? Date())) months",
                                  value: totalRentEstimated,
                                  valueColor: .red)

                        let rentSurplus = rentSideContributions.reduce(0) { $0 + $1.amount }
                        let ownerSurplus = ownerSideSurplus
                        if rentSurplus > 0 {
                            outlayRow(label: "Renter's surplus to invest (home cost > rent)",
                                      value: rentSurplus,
                                      valueColor: .indigo)
                        }
                        if ownerSurplus > 0 {
                            outlayRow(label: "Owner's surplus (rent > home cost)",
                                      value: ownerSurplus,
                                      valueColor: .green)
                        }
                    }
                }
                .padding(.vertical, 12)
                Divider()
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .padding(.horizontal, 16)
        }
    }

    private var modelConfigSection: some View {
        Section {
            VStack(spacing: 0) {
                VStack(spacing: 14) {
                    rowHeader("Model assumptions")

                    // Invest owner surplus toggle
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Invest owner's surplus in \(selectedBenchmark.displayName)")
                                .font(.subheadline.weight(.semibold))
                            Text(investOwnerSurplus
                                 ? "Surplus earnings (when rent > home cost) grow in the market alongside your equity."
                                 : "Surplus earnings (when rent > home cost) sit as cash — no growth.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $investOwnerSurplus)
                            .labelsHidden()
                    }

                    Divider()

                    // Tax toggle
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(asset.collectsRentReceived
                                 ? "Apply tax on all gains"
                                 : "Apply tax on S&P growth")
                                .font(.subheadline.weight(.semibold))
                            Text(asset.collectsRentReceived
                                 ? "Tax applied to both market gains and rental income cash flow — this is an investment property, so both are taxable."
                                 : "Home sale is assumed tax-free (primary-residence exclusion). Market gains are taxed at your effective rate.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $applyTax)
                            .labelsHidden()
                            .onChange(of: applyTax) { _, _ in saveTaxSettings() }
                    }
                    if applyTax {
                        HStack {
                            Text("Tax rate")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                taxRateInputText = String(Int((taxRate * 100).rounded()))
                                showingTaxEditor = true
                            } label: {
                                HStack(spacing: 4) {
                                    Text("\(Int((taxRate * 100).rounded()))%")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.indigo)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.indigo)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.indigo.opacity(0.1))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 12)
                Divider()
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .padding(.horizontal, 16)
        }
    }

    private var chartSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Wealth Over Time")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Menu {
                        ForEach(Benchmark.allCases) { benchmark in
                            Button {
                                if storeManager.isPremium || benchmark.isFree {
                                    selectedBenchmark = benchmark
                                } else {
                                    showingPaywall = true
                                }
                            } label: {
                                HStack {
                                    Text(benchmark.displayName)
                                    if benchmark == selectedBenchmark {
                                        Image(systemName: "checkmark")
                                    } else if !storeManager.isPremium && !benchmark.isFree {
                                        Image(systemName: "lock.fill")
                                            .font(.caption2)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(selectedBenchmark.displayName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.indigo)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.indigo)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.indigo.opacity(0.1))
                        .clipShape(Capsule())
                    }
                }

                ChartTimePeriodPicker(selected: $timePeriod)

                HStack(spacing: 16) {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1).fill(Color.green).frame(width: 14, height: 3)
                        Text("Buying wealth").font(.caption2)
                    }
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1).fill(Color.indigo).frame(width: 14, height: 3)
                        Text(asset.collectsRentReceived
                             ? "Skip + \(selectedBenchmark.displayName)"
                             : "Renting + \(selectedBenchmark.displayName)")
                            .font(.caption2)
                    }
                }

                if loading {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Loading benchmark…").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).frame(height: 220)
                } else if let errorText {
                    VStack(spacing: 8) {
                        Image(systemName: "wifi.exclamationmark").font(.title2).foregroundStyle(.secondary)
                        Text(errorText).font(.caption).foregroundStyle(.secondary)
                        Button("Retry") { loadBenchmarkData() }.font(.caption)
                    }
                    .frame(maxWidth: .infinity).frame(height: 220)
                } else {
                    chartView
                }
            }
            .padding(.vertical, 8)
        }
    }

    // MARK: - Hover helpers

    /// The home-wealth point nearest to `selectedChartDate`
    private var selectedHomeEntry: (date: Date, value: Double)? {
        guard let target = selectedChartDate,
              let nearest = nearestDate(to: target, in: homeWealthSeries.map(\.date)) else { return nil }
        return homeWealthSeries.first(where: { $0.date == nearest })
    }

    /// The rent-wealth point nearest to `selectedChartDate`
    private var selectedRentEntry: (date: Date, value: Double)? {
        guard let target = selectedChartDate,
              let nearest = nearestDate(to: target, in: rentWealthSeries.map(\.date)) else { return nil }
        return rentWealthSeries.first(where: { $0.date == nearest })
    }

    /// The date we anchor the rule mark to — prefer home series, fall back to rent.
    private var selectedAnnotationDate: Date? {
        selectedHomeEntry?.date ?? selectedRentEntry?.date
    }

    private func nearestDate(to target: Date, in dates: [Date]) -> Date? {
        guard !dates.isEmpty else { return nil }
        return dates.min(by: { abs($0.timeIntervalSince(target)) < abs($1.timeIntervalSince(target)) })
    }

    private var chartView: some View {
        Chart {
            ForEach(homeWealthSeries, id: \.date) { entry in
                LineMark(
                    x: .value("Date", entry.date),
                    y: .value("Value", entry.value),
                    series: .value("Series", "Home")
                )
                .foregroundStyle(Color.green)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
            }

            ForEach(rentWealthSeries, id: \.date) { entry in
                LineMark(
                    x: .value("Date", entry.date),
                    y: .value("Value", entry.value),
                    series: .value("Series", "Rent")
                )
                .foregroundStyle(Color.indigo)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 3]))
            }

            // Hover rule + annotation
            if let date = selectedAnnotationDate {
                RuleMark(x: .value("Date", date))
                    .foregroundStyle(Color.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let entry = selectedHomeEntry {
                                HStack(spacing: 6) {
                                    Circle().fill(Color.green).frame(width: 6, height: 6)
                                    Text("Home").font(.caption2)
                                    Spacer()
                                    Text(entry.value.formatted(.currency(code: "USD")))
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            if let entry = selectedRentEntry {
                                HStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 1).fill(Color.indigo).frame(width: 10, height: 2)
                                    Text(asset.collectsRentReceived ? "Skip + \(selectedBenchmark.displayName)" : "Rent + \(selectedBenchmark.displayName)")
                                        .font(.caption2)
                                    Spacer()
                                    Text(entry.value.formatted(.currency(code: "USD")))
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            if let home = selectedHomeEntry, let rent = selectedRentEntry {
                                let diff = home.value - rent.value
                                let sign = diff >= 0 ? "+" : ""
                                Text("Δ \(sign)\(diff.formatted(.currency(code: "USD")))")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(diff >= 0 ? Color.green : Color.orange)
                            }
                        }
                        .padding(10)
                        .frame(minWidth: 180)
                        .background(Color(.systemBackground))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisValueLabel { if let d = v.as(Double.self) { Text(d.abbreviated).font(.caption2) } }
                AxisGridLine()
            }
        }
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel { if let d = v.as(Date.self) { Text(d.formatted(.dateTime.month(.abbreviated).year(.twoDigits))).font(.caption2) } }
                AxisGridLine()
            }
        }
        .chartYScale(domain: chartMin...chartMax)
        .frame(height: 220)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard let plotFrame = proxy.plotFrame else { return }
                                let frame = geo[plotFrame]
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

    private var assumptionsSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showingAssumptions) {
                VStack(alignment: .leading, spacing: 8) {
                    bulletPoint("Rent is assumed flat — we don't model rent inflation.")
                    bulletPoint("Home sale is tax-free (primary-residence assumption).")
                    bulletPoint("Home equity doesn't account for selling costs (realtor fees, closing costs) which typically run 6–8% of sale price.")
                    bulletPoint("Mortgage interest tax deduction isn't modeled on either side.")
                    bulletPoint("Insurance, HOA, and maintenance tracked via the Other Costs field on each snapshot.")
                    bulletPoint("When rent exceeds home cost for a period, the owner's savings either compound in \(selectedBenchmark.displayName) or sit as cash — see the toggle above.")
                    bulletPoint("When home cost exceeds rent, the renter invests the difference in \(selectedBenchmark.displayName).")
                }
                .padding(.vertical, 6)
            } label: {
                Text("Assumptions")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Row helpers

    private func rowHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func outlayRow(label: String,
                           value: Double,
                           emphasized: Bool = false,
                           valueColor: Color = .primary) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(emphasized ? .subheadline.weight(.semibold) : .subheadline)
                .foregroundStyle(emphasized ? .primary : .secondary)
            Spacer()
            Text(value.formatted(.currency(code: "USD")))
                .font(emphasized ? .subheadline.weight(.bold) : .subheadline.weight(.semibold))
                .foregroundStyle(valueColor)
        }
    }

    private func bulletPoint(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•").foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
