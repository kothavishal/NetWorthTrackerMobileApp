import SwiftUI
import SwiftData
import Charts

struct IncomeView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var storeManager: StoreManager
    @Query(sort: \W2Record.year) private var w2Records: [W2Record]
    @Query(sort: \TaxReturn.year) private var taxReturns: [TaxReturn]
    @Query private var otherIncomes: [OtherIncome]
    @Query private var accounts: [Account]

    @State private var showingW2Year: IdentifiableInt? = nil
    @State private var showingTaxReturnYear: IdentifiableInt? = nil
    @State private var showingOtherIncomeYear: IdentifiableInt? = nil
    @State private var otherIncomeToEdit: OtherIncome? = nil
    @State private var otherIncomeToDelete: OtherIncome? = nil
    @State private var w2ToEdit: W2Record? = nil
    @State private var w2ToDelete: W2Record? = nil
    @State private var taxReturnToEdit: TaxReturn? = nil
    @State private var taxReturnToDelete: TaxReturn? = nil
    @State private var selectedOwner: String? = nil
    @State private var expandedYears: Set<Int> = []
    @State private var efficiencyExpanded: Bool = false
    @State private var fromYear: Int? = nil
    @State private var toYear: Int? = nil

    private var owners: [String] {
        Array(Set(w2Records.map(\.owner))).sorted()
    }

    private var allYearsAvailable: [Int] {
        Set(w2Records.map(\.year)).union(Set(taxReturns.map(\.year))).sorted()
    }

    private var effectiveFromYear: Int { fromYear ?? (allYearsAvailable.first ?? 2020) }
    private var effectiveToYear: Int { toYear ?? (allYearsAvailable.last ?? 2025) }

    private var isYearFiltered: Bool { fromYear != nil || toYear != nil }

    private var filteredW2s: [W2Record] {
        var result = w2Records.filter { $0.year >= effectiveFromYear && $0.year <= effectiveToYear }
        if let owner = selectedOwner { result = result.filter { $0.owner == owner } }
        return result
    }

    // MARK: - Yearly Totals

    /// Household yearly summary: prefer TaxReturn data when available, fall back to W-2 sums
    private var isPersonFilter: Bool { selectedOwner != nil }

    private var yearlyTotals: [(year: Int, gross: Double, totalComp: Double, payroll: Double, incomeTax: Double, totalTax: Double, net: Double, contrib401k: Double, contribHSA: Double, otherInc: Double, deductions: Double, filingStatus: String)] {
        let allYears: [Int]
        if isPersonFilter {
            allYears = Set(filteredW2s.map(\.year)).sorted()
        } else {
            allYears = Set(w2Records.map(\.year)).union(Set(taxReturns.map(\.year))).union(Set(otherIncomes.map(\.year)))
                .filter { $0 >= effectiveFromYear && $0 <= effectiveToYear }
                .sorted()
        }

        return allYears.map { year in
            let yearW2s = filteredW2s.filter { $0.year == year }
            let yearReturn = isPersonFilter ? nil : taxReturns.first(where: { $0.year == year })

            // Per-person: use only their W-2 data. Household: prefer TaxReturn if available.
            let gross: Double
            if isPersonFilter {
                gross = yearW2s.reduce(0) { $0 + $1.grossIncome }
            } else {
                gross = (yearReturn?.grossIncome ?? 0) > 0
                    ? yearReturn!.grossIncome
                    : yearW2s.reduce(0) { $0 + $1.grossIncome }
            }

            let contrib401k = yearW2s.reduce(0) { $0 + $1.contribution401k }
            let contribHSA = yearW2s.reduce(0) { $0 + $1.contributionHSA }
            let otherPreTax = yearW2s.reduce(0) { $0 + $1.otherPreTaxDeductions }
            let yearOtherIncTotal: Double
            if isPersonFilter {
                let allW2sForYear = w2Records.filter { $0.year == year }
                let personCount = max(1, Double(Set(allW2sForYear.map(\.owner)).count))
                let trOtherInc = taxReturns.first(where: { $0.year == year })?.otherIncome ?? 0
                yearOtherIncTotal = trOtherInc / personCount
            } else {
                yearOtherIncTotal = taxReturns.first(where: { $0.year == year })?.otherIncome ?? 0
            }
            let totalComp = gross + contrib401k + contribHSA + otherPreTax + yearOtherIncTotal

            let payroll: Double
            if !isPersonFilter, let tr = yearReturn, (tr.socialSecurityTax + tr.medicareTax) > 0 {
                payroll = tr.socialSecurityTax + tr.medicareTax
            } else {
                payroll = yearW2s.reduce(0) { $0 + $1.payrollTax }
            }

            let incomeTax: Double
            let totalTax: Double
            let deductions: Double
            let filingStatus: String

            if isPersonFilter {
                // Allocate joint income taxes proportionally based on income share
                let yearReturn = taxReturns.first(where: { $0.year == year })
                let allW2sForYear = w2Records.filter { $0.year == year }
                let householdGross = allW2sForYear.reduce(0.0) { $0 + $1.grossIncome + $1.contribution401k + $1.contributionHSA + $1.otherPreTaxDeductions }
                let personShare = householdGross > 0 ? totalComp / householdGross : 0

                let jointIncomeTax = yearReturn?.totalIncomeTax ?? 0
                incomeTax = jointIncomeTax * personShare
                totalTax = payroll + incomeTax
                let jointDeductions = yearReturn?.deductions ?? 0
                deductions = jointDeductions * personShare
                filingStatus = yearReturn?.filingStatus.shortLabel ?? "—"
            } else {
                incomeTax = yearReturn?.totalIncomeTax ?? 0
                totalTax = yearReturn?.totalTax ?? (payroll + incomeTax)
                deductions = yearReturn?.deductions ?? 0
                filingStatus = yearReturn?.filingStatus.shortLabel ?? "—"
            }

            let net = totalComp - totalTax

            return (
                year: year,
                gross: gross,
                totalComp: totalComp,
                payroll: payroll,
                incomeTax: incomeTax,
                totalTax: totalTax,
                net: net,
                contrib401k: contrib401k,
                contribHSA: contribHSA,
                otherInc: yearOtherIncTotal,
                deductions: deductions,
                filingStatus: filingStatus
            )
        }
    }

    /// Net worth at end of each year
    private func netWorthAtEndOfYear(_ year: Int) -> Double? {
        let endOfYear = Calendar.current.date(from: DateComponents(year: year, month: 12, day: 31))!
        var total = 0.0
        var hasData = false
        for account in accounts {
            let share: Double
            if let owner = selectedOwner {
                guard account.isOwnedBy(owner) else { continue }
                share = account.ownerShare(for: owner)
            } else {
                share = 1.0
            }
            // Use pre-sorted snapshots and break early
            var lastBalance = 0.0
            for snapshot in account.sortedSnapshots {
                if Calendar.current.startOfDay(for: snapshot.date) <= endOfYear {
                    lastBalance = snapshot.balance
                } else {
                    break
                }
            }
            if lastBalance != 0 || !account.sortedSnapshots.isEmpty {
                total += (account.category.isAsset ? lastBalance : -lastBalance) * share
                hasData = true
            }
        }
        return hasData ? total : nil
    }

    /// Wealth efficiency = NW change / net income after tax
    private var wealthEfficiency: [(year: Int, netIncome: Double, netWorth: Double, nwChange: Double, efficiency: Double)] {
        return yearlyTotals.compactMap { entry in
            guard entry.net > 0,
                  let nwEnd = netWorthAtEndOfYear(entry.year) else { return nil }
            let nwStart = netWorthAtEndOfYear(entry.year - 1) ?? 0
            let nwChange = nwEnd - nwStart
            let efficiency = entry.net > 0 ? (nwChange / entry.net) * 100 : 0
            return (year: entry.year, netIncome: entry.net, netWorth: nwEnd, nwChange: nwChange, efficiency: efficiency)
        }
    }

    /// Cumulative net income vs net worth per year
    private var incomeVsNetWorth: [(year: Int, cumulativeNet: Double, netWorth: Double)] {
        var cumulative = 0.0
        return yearlyTotals.compactMap { entry in
            guard entry.totalComp > 0 else { return nil }
            cumulative += entry.net
            guard let nw = netWorthAtEndOfYear(entry.year) else { return nil }
            return (year: entry.year, cumulativeNet: cumulative, netWorth: nw)
        }
    }

    /// Per-person gross + household total per year for the breakdown chart
    private var perPersonGrossData: [(year: Int, total: Double, byOwner: [(owner: String, gross: Double)])] {
        let years = Set(w2Records.map(\.year)).filter { $0 >= effectiveFromYear && $0 <= effectiveToYear }.sorted()
        return years.compactMap { year in
            let yearW2s = w2Records.filter { $0.year == year }
            guard !yearW2s.isEmpty else { return nil }
            let byOwner = owners.compactMap { owner -> (owner: String, gross: Double)? in
                let ownerW2s = yearW2s.filter { $0.owner == owner }
                guard !ownerW2s.isEmpty else { return nil }
                let gross = ownerW2s.reduce(0.0) { $0 + $1.grossIncome + $1.contribution401k + $1.contributionHSA + $1.otherPreTaxDeductions }
                return (owner: owner, gross: gross)
            }
            let total = byOwner.reduce(0.0) { $0 + $1.gross }
            return (year: year, total: total, byOwner: byOwner)
        }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                ownerFilterSection
                summarySection
                taxYearsSection
            }
            .navigationTitle("Income")
            .listStyle(.plain)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if allYearsAvailable.count >= 3 {
                        HStack(spacing: 6) {
                            Menu {
                                Button("All") { fromYear = nil }
                                Divider()
                                ForEach(allYearsAvailable, id: \.self) { yr in
                                    Button(String(yr)) { fromYear = yr }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(String(effectiveFromYear))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.indigo)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundStyle(.indigo)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Color.indigo.opacity(0.1))
                                .clipShape(Capsule())
                            }

                            Text("–")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Menu {
                                Button("All") { toYear = nil }
                                Divider()
                                ForEach(allYearsAvailable, id: \.self) { yr in
                                    Button(String(yr)) { toYear = yr }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(String(effectiveToYear))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.indigo)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundStyle(.indigo)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Color.indigo.opacity(0.1))
                                .clipShape(Capsule())
                            }

                            if isYearFiltered {
                                Button {
                                    fromYear = nil
                                    toYear = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showingW2Year = IdentifiableInt(value: 0) } label: {
                            Label("Add W-2", systemImage: "doc.text")
                        }
                        Button { showingTaxReturnYear = IdentifiableInt(value: 0) } label: {
                            Label("Add Tax Return", systemImage: "building.columns")
                        }
                        Button { showingOtherIncomeYear = IdentifiableInt(value: 0) } label: {
                            Label("Add Other Income", systemImage: "chart.line.uptrend.xyaxis")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $showingW2Year) { item in W2FormView(preSelectedYear: item.value > 0 ? item.value : nil) }
            .sheet(item: $showingTaxReturnYear) { item in TaxReturnFormView(preSelectedYear: item.value > 0 ? item.value : nil) }
            .sheet(item: $showingOtherIncomeYear) { item in OtherIncomeFormView(preSelectedYear: item.value > 0 ? item.value : nil) }
            .sheet(item: $w2ToEdit) { record in W2FormView(record: record) }
            .sheet(item: $taxReturnToEdit) { tr in TaxReturnFormView(taxReturn: tr) }
            .sheet(item: $otherIncomeToEdit) { inc in OtherIncomeFormView(income: inc) }
            .alert("Delete W-2?", isPresented: w2DeletePresented, presenting: w2ToDelete) { record in
                Button("Delete", role: .destructive) {
                    // Capture year + the record's ID BEFORE deleting so we can
                    // exclude it from the tax-return recalc (the @Query re-fetch
                    // isn't synchronous with this handler)
                    let year = record.year
                    let deletedID = record.id
                    modelContext.delete(record)
                    w2ToDelete = nil
                    // Update the TaxReturn to reflect removed W-2
                    updateTaxReturnAfterW2Change(year: year, excludingID: deletedID)
                }
                Button("Cancel", role: .cancel) { w2ToDelete = nil }
            } message: { record in
                Text("Remove \(record.year) W-2 for \(record.owner)?")
            }
            .alert("Delete Tax Return?", isPresented: trDeletePresented, presenting: taxReturnToDelete) { tr in
                Button("Delete", role: .destructive) { modelContext.delete(tr); taxReturnToDelete = nil }
                Button("Cancel", role: .cancel) { taxReturnToDelete = nil }
            } message: { tr in
                Text("Remove \(tr.year) tax return?")
            }
            .alert("Delete Income?", isPresented: otherIncDeletePresented, presenting: otherIncomeToDelete) { inc in
                Button("Delete", role: .destructive) { modelContext.delete(inc); otherIncomeToDelete = nil }
                Button("Cancel", role: .cancel) { otherIncomeToDelete = nil }
            } message: { inc in
                Text("Remove \(inc.category.rawValue) for \(String(inc.year))?")
            }
        }
    }

    // MARK: - Extracted Sections

    @ViewBuilder
    private var ownerFilterSection: some View {
        if owners.count >= 2 {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ownerChip(name: "Household", isSelected: selectedOwner == nil) {
                            selectedOwner = nil
                        }
                        ForEach(owners, id: \.self) { ownerName in
                            let isSelected = selectedOwner == ownerName
                            ownerChip(name: ownerName, isSelected: isSelected) {
                                selectedOwner = isSelected ? nil : ownerName
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var summarySection: some View {
        if !yearlyTotals.isEmpty, yearlyTotals.contains(where: { $0.totalComp > 0 }) {
            Section {
                incomeSummaryCard
            }
        }

        if incomeVsNetWorth.count >= 2 {
            if storeManager.isPremium {
                Section(header: VStack(alignment: .leading, spacing: 2) {
                    Text("Earnings vs Net Worth")
                    Text("Cumulative take-home vs what you've built")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }) {
                    IncomeVsNetWorthChart(data: incomeVsNetWorth)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                }
            } else {
                Section(header: VStack(alignment: .leading, spacing: 2) {
                    Text("Earnings vs Net Worth")
                    Text("Cumulative take-home vs what you've built")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }) {
                    ZStack {
                        // Sample chart preview
                        VStack(spacing: 4) {
                            HStack(spacing: 12) {
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2).fill(Color.blue.opacity(0.5)).frame(width: 14, height: 3)
                                    Text("Earned").font(.caption2).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2).fill(Color.green.opacity(0.5)).frame(width: 14, height: 3)
                                    Text("Net Worth").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            GeometryReader { geo in
                                let w = geo.size.width
                                let h: CGFloat = 180
                                // Earned line (higher)
                                Path { path in
                                    let pts: [CGFloat] = [0.15, 0.28, 0.40, 0.52, 0.62, 0.72, 0.80, 0.88]
                                    for (i, p) in pts.enumerated() {
                                        let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                                        let y = h * (1 - p)
                                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                }
                                .stroke(Color.blue.opacity(0.5), lineWidth: 2)
                                // Net worth line (lower, with area)
                                Path { path in
                                    let pts: [CGFloat] = [0.10, 0.18, 0.27, 0.35, 0.44, 0.50, 0.58, 0.68]
                                    for (i, p) in pts.enumerated() {
                                        let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                                        let y = h * (1 - p)
                                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                }
                                .stroke(Color.green.opacity(0.5), lineWidth: 2)
                                // Area fill under net worth
                                Path { path in
                                    let pts: [CGFloat] = [0.10, 0.18, 0.27, 0.35, 0.44, 0.50, 0.58, 0.68]
                                    for (i, p) in pts.enumerated() {
                                        let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                                        let y = h * (1 - p)
                                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                    path.addLine(to: CGPoint(x: w, y: h))
                                    path.addLine(to: CGPoint(x: 0, y: h))
                                    path.closeSubpath()
                                }
                                .fill(Color.green.opacity(0.08))
                            }
                            .frame(height: 180)
                        }
                        .blur(radius: 4)
                        .allowsHitTesting(false)

                        PremiumBlurOverlay(label: "Unlock Earnings vs Net Worth")
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                }
            }
        }

        if !wealthEfficiency.isEmpty {
            if storeManager.isPremium {
                wealthEfficiencySection
            } else {
                Section(header: VStack(alignment: .leading, spacing: 2) {
                    Text("Wealth Efficiency")
                    Text("How much of your income becomes net worth")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }) {
                    ZStack {
                        // Sample data rows
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(["2022", "2023", "2024"], id: \.self) { year in
                                HStack {
                                    Text(year)
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("68%")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.green)
                                        Text("NW +$89K / Net $131K")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .blur(radius: 5)
                        .allowsHitTesting(false)

                        PremiumBlurOverlay(label: "Unlock Wealth Efficiency")
                    }
                }
            }
        }

        if perPersonGrossData.count >= 2 {
            if storeManager.isPremium {
                Section(header: VStack(alignment: .leading, spacing: 2) {
                    Text("Income Trend")
                    Text(owners.count >= 2
                         ? "Total compensation breakdown per person"
                         : "Total compensation over time")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }) {
                    PerPersonIncomeChart(data: perPersonGrossData, owners: owners)
                }
            } else {
                Section(header: VStack(alignment: .leading, spacing: 2) {
                    Text("Income Trend")
                    Text(owners.count >= 2
                         ? "Total compensation breakdown per person"
                         : "Total compensation over time")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }) {
                    ZStack {
                        // Sample preview — blurred
                        VStack(spacing: 4) {
                            HStack(spacing: 12) {
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2).fill(Color.indigo.opacity(0.6)).frame(width: 14, height: 3)
                                    Text("Total").font(.caption2).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2).fill(Color.blue.opacity(0.6)).frame(width: 14, height: 3)
                                    Text("Person A").font(.caption2).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2).fill(Color.orange.opacity(0.6)).frame(width: 14, height: 3)
                                    Text("Person B").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            GeometryReader { geo in
                                let w = geo.size.width
                                let h: CGFloat = 180
                                // Total line
                                Path { path in
                                    let pts: [CGFloat] = [0.45, 0.50, 0.58, 0.65, 0.72, 0.80, 0.88]
                                    for (i, p) in pts.enumerated() {
                                        let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                                        let y = h * (1 - p)
                                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                }
                                .stroke(Color.indigo.opacity(0.6), lineWidth: 2.5)

                                Path { path in
                                    let pts: [CGFloat] = [0.30, 0.32, 0.38, 0.42, 0.46, 0.50, 0.55]
                                    for (i, p) in pts.enumerated() {
                                        let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                                        let y = h * (1 - p)
                                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                }
                                .stroke(Color.blue.opacity(0.6), lineWidth: 1.5)

                                Path { path in
                                    let pts: [CGFloat] = [0.20, 0.22, 0.24, 0.28, 0.32, 0.35, 0.38]
                                    for (i, p) in pts.enumerated() {
                                        let x = w * CGFloat(i) / CGFloat(pts.count - 1)
                                        let y = h * (1 - p)
                                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                }
                                .stroke(Color.orange.opacity(0.6), lineWidth: 1.5)
                            }
                            .frame(height: 180)
                        }
                        .blur(radius: 5)
                        .allowsHitTesting(false)

                        PremiumBlurOverlay(label: "Unlock Income Trend")
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                }
            }
        }
    }

    private var incomeSummaryCard: some View {
        let lifetimeComp = yearlyTotals.reduce(0.0) { $0 + $1.totalComp }
        let lifetimeTax = yearlyTotals.reduce(0.0) { $0 + $1.totalTax }
        let lifetimeNet = yearlyTotals.reduce(0.0) { $0 + $1.net }
        let lifetime401k = yearlyTotals.reduce(0.0) { $0 + $1.contrib401k }
        let lifetimeHSA = yearlyTotals.reduce(0.0) { $0 + $1.contribHSA }
        let lifetimeOther = yearlyTotals.reduce(0.0) { $0 + $1.otherInc }
        let currentYear = Calendar.current.component(.year, from: Date())
        let currentNW = netWorthAtEndOfYear(currentYear) ?? netWorthAtEndOfYear(currentYear - 1) ?? 0
        let yearRange = yearlyTotals.isEmpty ? "" :
            "\(String(yearlyTotals.first!.year))–\(String(yearlyTotals.last!.year))"

        return VStack(spacing: 6) {
            Text(selectedOwner ?? "Lifetime Income")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(lifetimeComp.formatted(.currency(code: "USD")))
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Total Income (\(yearRange))")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                summaryBadge(title: "Total Tax", value: lifetimeTax, color: .red)
                summaryBadge(title: "Net Income", value: lifetimeNet, color: .green)
                summaryBadge(title: "Net Worth", value: currentNW, color: .blue)
            }

            HStack(spacing: 16) {
                let rate = lifetimeComp > 0 ? (lifetimeTax / lifetimeComp) * 100 : 0
                summaryBadge(title: "Tax Rate", value: nil, color: .orange, text: "\(String(format: "%.1f", rate))%")
                if lifetime401k > 0 {
                    summaryBadge(title: "401k", value: lifetime401k, color: .indigo)
                }
                if lifetimeHSA > 0 {
                    summaryBadge(title: "HSA", value: lifetimeHSA, color: .teal)
                }
                if lifetimeOther > 0 {
                    summaryBadge(title: "Other Inc", value: lifetimeOther, color: .purple)
                }
            }
            .padding(.top, 0)

            if currentNW > 0 && lifetimeNet > 0 {
                let retained = (currentNW / lifetimeNet) * 100
                Text("\(String(format: "%.0f", retained))% retained as net worth")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var wealthEfficiencySection: some View {
        Section(header: Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                efficiencyExpanded.toggle()
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wealth Efficiency")
                    Text("How much of your income becomes net worth")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: efficiencyExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }) {
            if efficiencyExpanded {
                ForEach(wealthEfficiency, id: \.year) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(efficiencyColor(entry.efficiency))
                                .frame(width: 10, height: 10)
                            Text(String(entry.year))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            efficiencyBadge(entry.efficiency)
                        }
                        HStack(spacing: 16) {
                            miniStat(title: "Net Worth", value: entry.netWorth, color: .indigo)
                            miniStat(title: "NW Change", value: entry.nwChange, color: entry.nwChange >= 0 ? .blue : .red)
                            miniStat(title: "Net Income", value: entry.netIncome, color: .green)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func efficiencyColor(_ pct: Double) -> Color {
        if pct > 100 { return .green }
        if pct >= 50 { return .blue }
        if pct >= 0 { return .orange }
        return .red
    }

    private func efficiencyLabel(_ pct: Double) -> String {
        if pct > 100 { return "Investments driving growth" }
        if pct >= 50 { return "Strong savings + market" }
        if pct >= 0 { return "Modest growth" }
        return "Wealth declined"
    }

    private func efficiencyBadge(_ pct: Double) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(String(format: "%.0f", pct))%")
                .font(.caption.weight(.bold))
                .foregroundStyle(efficiencyColor(pct))
            Text(efficiencyLabel(pct))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var taxYearsSection: some View {
        Section(header: HStack {
            Text("Tax Years")
            Spacer()
            Menu {
                Button { showingW2Year = IdentifiableInt(value: 0) } label: {
                    Label("Add W-2", systemImage: "doc.text")
                }
                Button { showingTaxReturnYear = IdentifiableInt(value: 0) } label: {
                    Label("Add Tax Return", systemImage: "building.columns")
                }
                Button { showingOtherIncomeYear = IdentifiableInt(value: 0) } label: {
                    Label("Add Other Income", systemImage: "chart.line.uptrend.xyaxis")
                }
            } label: {
                Image(systemName: "plus.circle").font(.caption)
            }
        }) {
            if taxReturns.isEmpty && w2Records.isEmpty && otherIncomes.isEmpty {
                ContentUnavailableView(
                    "No Records",
                    systemImage: "doc.text",
                    description: Text("Tap + to add a W-2 or Tax Return.")
                )
            } else {
                let allYears = Set(taxReturns.map(\.year)).union(Set(w2Records.map(\.year))).union(Set(otherIncomes.map(\.year)))
                    .filter { $0 >= effectiveFromYear && $0 <= effectiveToYear }
                    .sorted(by: >)
                ForEach(allYears, id: \.self) { year in
                    taxYearGroup(year: year)
                }
            }
        }
    }

    @ViewBuilder
    private func taxYearGroup(year: Int) -> some View {
        let yearReturn = taxReturns.first(where: { $0.year == year })
        let yearW2s = w2Records.filter { $0.year == year }.sorted { $0.owner < $1.owner }
        let isExpanded = expandedYears.contains(year)

        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                if isExpanded { expandedYears.remove(year) }
                else { expandedYears.insert(year) }
            }
        } label: {
            taxYearHeader(year: year, yearReturn: yearReturn, yearW2s: yearW2s, isExpanded: isExpanded)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            if let tr = yearReturn {
                Button { taxReturnToEdit = tr } label: {
                    Label("Edit Return", systemImage: "pencil")
                }.tint(.indigo)
            }
        }
        .swipeActions(edge: .trailing) {
            if let tr = yearReturn {
                Button(role: .destructive) { taxReturnToDelete = tr } label: {
                    Label("Delete Return", systemImage: "trash")
                }
            }
        }

        if isExpanded {
            // Compute income shares for allocating total tax from joint return
            let householdComp = yearW2s.reduce(0.0) { $0 + $1.grossIncome + $1.contribution401k + $1.contributionHSA + $1.otherPreTaxDeductions }
            let actualFed = yearReturn?.actualFederalTax ?? yearW2s.reduce(0.0) { $0 + $1.federalWithheld }
            let actualState = yearReturn?.actualStateTax ?? yearW2s.reduce(0.0) { $0 + $1.stateWithheld }
            // Split other income equally among all W-2 holders
            let yearOtherInc = yearReturn?.otherIncome ?? 0
            let personCount = max(1, Double(Set(yearW2s.map(\.owner)).count))
            let otherIncPerPerson = yearOtherInc / personCount

            ForEach(yearW2s) { record in
                let personW2Comp = record.grossIncome + record.contribution401k + record.contributionHSA + record.otherPreTaxDeductions
                let personTotalComp = personW2Comp + otherIncPerPerson
                let householdTotalComp = householdComp + yearOtherInc
                let share = householdTotalComp > 0 ? personTotalComp / householdTotalComp : 0
                let fedAdjust = (actualFed * share) - record.federalWithheld
                let stateAdjust = (actualState * share) - record.stateWithheld
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.indigo.opacity(0.3))
                        .frame(width: 3)
                        .padding(.trailing, 12)
                    W2RecordRow(record: record,
                                allocatedExtraFederal: fedAdjust,
                                allocatedExtraState: stateAdjust,
                                allocatedOtherIncome: otherIncPerPerson)
                }
                .padding(.leading, 8)
                .swipeActions(edge: .leading) {
                    Button { w2ToEdit = record } label: {
                        Label("Edit", systemImage: "pencil")
                    }.tint(.indigo)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { w2ToDelete = record } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }

            if yearReturn == nil {
                Button {
                    showingTaxReturnYear = IdentifiableInt(value: year)
                } label: {
                    Label("Add Tax Return for \(String(year))", systemImage: "plus.circle")
                        .font(.caption).foregroundStyle(.indigo)
                }
                .padding(.leading, 23)
            }

            Button {
                showingW2Year = IdentifiableInt(value: year)
            } label: {
                Label("Add W-2 for \(String(year))", systemImage: "plus.circle")
                    .font(.caption).foregroundStyle(.indigo)
            }
            .padding(.leading, 23)

            // Other income rows for this year
            let yearOtherIncRecords = otherIncomes.filter { $0.year == year }
            if !yearOtherIncRecords.isEmpty {
                ForEach(yearOtherIncRecords) { inc in
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(Color.purple.opacity(0.3))
                            .frame(width: 3)
                            .padding(.trailing, 12)
                        HStack {
                            Text("\(inc.category.emoji) \(inc.category.rawValue)")
                                .font(.caption)
                            if !inc.note.isEmpty {
                                Text("· \(inc.note)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(inc.amount.formatted(.currency(code: "USD")))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.purple)
                        }
                    }
                    .padding(.leading, 8)
                    .swipeActions(edge: .leading) {
                        Button { otherIncomeToEdit = inc } label: {
                            Label("Edit", systemImage: "pencil")
                        }.tint(.indigo)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { otherIncomeToDelete = inc } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }

            Button {
                showingOtherIncomeYear = IdentifiableInt(value: year)
            } label: {
                Label("Add Other Income", systemImage: "plus.circle")
                    .font(.caption).foregroundStyle(.purple)
            }
            .padding(.leading, 23)
        }
    }

    private func taxYearHeader(year: Int, yearReturn: TaxReturn?, yearW2s: [W2Record], isExpanded: Bool) -> some View {
        let preTax = yearW2s.reduce(0.0) { $0 + $1.contribution401k + $1.contributionHSA + $1.otherPreTaxDeductions }
        let k401 = yearW2s.reduce(0.0) { $0 + $1.contribution401k }
        let hsa = yearW2s.reduce(0.0) { $0 + $1.contributionHSA }
        let otherPre = yearW2s.reduce(0.0) { $0 + $1.otherPreTaxDeductions }
        let fedWithheld = yearW2s.reduce(0.0) { $0 + $1.federalWithheld }
        let stateWithheld = yearW2s.reduce(0.0) { $0 + $1.stateWithheld }
        return HStack {
            if let tr = yearReturn {
                TaxReturnRow(taxReturn: tr, preTaxContributions: preTax,
                             contrib401k: k401, contribHSA: hsa, contribOther: otherPre,
                             w2FederalWithheld: fedWithheld, w2StateWithheld: stateWithheld)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(String(year))
                            .font(.subheadline.weight(.semibold))
                        Text("·").foregroundStyle(.secondary)
                        Text("W-2s only")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    let totalGross = yearW2s.reduce(0) { $0 + $1.grossIncome }
                    Text("Gross: \(totalGross.abbreviated)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private var w2DeletePresented: Binding<Bool> {
        Binding(get: { w2ToDelete != nil }, set: { if !$0 { w2ToDelete = nil } })
    }

    private var trDeletePresented: Binding<Bool> {
        Binding(get: { taxReturnToDelete != nil }, set: { if !$0 { taxReturnToDelete = nil } })
    }

    private var otherIncDeletePresented: Binding<Bool> {
        Binding(get: { otherIncomeToDelete != nil }, set: { if !$0 { otherIncomeToDelete = nil } })
    }

    private func updateTaxReturnAfterW2Change(year: Int, excludingID: UUID? = nil) {
        // Fetch directly from the model context so we get the latest state
        // (@Query may lag behind recent deletes/edits). The excludingID param
        // guards against the just-deleted record still appearing in results.
        let descriptor = FetchDescriptor<W2Record>(predicate: #Predicate { $0.year == year })
        let fetched = (try? modelContext.fetch(descriptor)) ?? []
        let remainingW2s = fetched.filter { $0.id != excludingID }

        let totalGross = remainingW2s.reduce(0.0) { $0 + $1.grossIncome }
        let totalSS = remainingW2s.reduce(0.0) { $0 + $1.socialSecurityTax }
        let totalMedicare = remainingW2s.reduce(0.0) { $0 + $1.medicareTax }
        let totalFedWithheld = remainingW2s.reduce(0.0) { $0 + $1.federalWithheld }
        let totalStateWithheld = remainingW2s.reduce(0.0) { $0 + $1.stateWithheld }

        let trDescriptor = FetchDescriptor<TaxReturn>(predicate: #Predicate { $0.year == year })
        let matching = (try? modelContext.fetch(trDescriptor)) ?? []

        if let taxReturn = matching.first {
            taxReturn.grossIncome = totalGross
            taxReturn.socialSecurityTax = totalSS
            taxReturn.medicareTax = totalMedicare
            // Only lower federal/state if they equal the previous W-2 total
            // (i.e. user hadn't overridden with their own actual tax liability).
            // Otherwise leave manual overrides alone.
            if taxReturn.federalTax < totalFedWithheld {
                taxReturn.federalTax = totalFedWithheld
            }
            if taxReturn.stateTax < totalStateWithheld {
                taxReturn.stateTax = totalStateWithheld
            }
        }
        try? modelContext.save()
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

    private func summaryBadge(title: String, value: Double?, color: Color, text: String? = nil) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(text ?? (value?.abbreviated ?? "$0"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }

    private func miniStat(title: String, value: Double? = nil, color: Color, text: String? = nil) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(text ?? (value?.abbreviated ?? "$0"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Income Chart

// MARK: - Per-Person Income Chart

struct PerPersonIncomeChart: View {
    let data: [(year: Int, total: Double, byOwner: [(owner: String, gross: Double)])]
    let owners: [String]
    @State private var selectedYear: Int? = nil

    private let palette: [Color] = [.blue, .orange, .pink, .teal, .purple, .cyan]

    private func color(for owner: String) -> Color {
        guard let idx = owners.firstIndex(of: owner) else { return .gray }
        return palette[(idx + 1) % palette.count]
    }

    private struct ChartEntry: Identifiable {
        let id = UUID()
        let year: Int
        let series: String
        let value: Double
    }

    private func shortYear(_ year: Int) -> String {
        "'\(String(format: "%02d", year % 100))"
    }

    private var chartData: [ChartEntry] {
        // When there's a single owner, the owner's line equals the Total line.
        // Skip the per-owner series to avoid drawing identical lines on top of
        // each other (one legend entry for "Total" is enough).
        let includeOwnerSeries = owners.count >= 2
        return data.flatMap { entry in
            var entries = [ChartEntry(year: entry.year, series: "Total", value: entry.total)]
            if includeOwnerSeries {
                for ownerEntry in entry.byOwner {
                    entries.append(ChartEntry(year: entry.year, series: ownerEntry.owner, value: ownerEntry.gross))
                }
            }
            return entries
        }
    }

    private var selectedEntry: (year: Int, total: Double, byOwner: [(owner: String, gross: Double)])? {
        guard let year = selectedYear else { return nil }
        return data.first(where: { $0.year == year })
    }

    var body: some View {
        let showOwners = owners.count >= 2
        VStack(alignment: .leading, spacing: 8) {
            // Legend
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1).fill(Color.indigo).frame(width: 14, height: 3)
                        Text("Total").font(.caption2)
                    }
                    if showOwners {
                        ForEach(owners, id: \.self) { owner in
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 1).fill(color(for: owner)).frame(width: 14, height: 3)
                                Text(owner).font(.caption2)
                            }
                        }
                    }
                }
            }

            Chart {
                ForEach(chartData) { entry in
                    LineMark(
                        x: .value("Year", shortYear(entry.year)),
                        y: .value("Gross", entry.value),
                        series: .value("Series", entry.series)
                    )
                    .foregroundStyle(entry.series == "Total" ? Color.indigo : color(for: entry.series))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: entry.series == "Total" ? 2.5 : 1.5))

                    PointMark(
                        x: .value("Year", shortYear(entry.year)),
                        y: .value("Gross", entry.value)
                    )
                    .foregroundStyle(entry.series == "Total" ? Color.indigo : color(for: entry.series))
                    .symbolSize(entry.series == "Total" ? 30 : 20)
                }

                if let selected = selectedEntry {
                    RuleMark(x: .value("Year", shortYear(selected.year)))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(selected.year))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 6) {
                                    Circle().fill(Color.indigo).frame(width: 6, height: 6)
                                    Text("Total").font(.caption2)
                                    Spacer()
                                    Text(selected.total.abbreviated)
                                        .font(.caption.weight(.semibold))
                                }
                                if showOwners {
                                    ForEach(selected.byOwner, id: \.owner) { entry in
                                        HStack(spacing: 6) {
                                            Circle().fill(color(for: entry.owner)).frame(width: 6, height: 6)
                                            Text(entry.owner).font(.caption2)
                                            Spacer()
                                            Text(entry.gross.abbreviated)
                                                .font(.caption.weight(.semibold))
                                        }
                                    }
                                }
                            }
                            .padding(10)
                            .frame(minWidth: 150)
                            .background(Color(.systemBackground))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                }
            }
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
                                    let fraction = xPosition / frame.width
                                    let index = Int(round(fraction * Double(data.count - 1)))
                                    let clampedIndex = max(0, min(data.count - 1, index))
                                    selectedYear = data[clampedIndex].year
                                }
                                .onEnded { _ in selectedYear = nil }
                        )
                }
            }
            .frame(height: 220)
            .padding(.vertical, 8)
        }
    }
}

// MARK: - Earnings vs Net Worth Chart

struct IncomeVsNetWorthChart: View {
    let data: [(year: Int, cumulativeNet: Double, netWorth: Double)]
    @State private var selectedYear: Int? = nil

    private struct ChartEntry: Identifiable {
        let id = UUID()
        let year: Int
        let series: String
        let value: Double
    }

    private var chartData: [ChartEntry] {
        data.flatMap { entry in
            [
                ChartEntry(year: entry.year, series: "Cumulative Net Income", value: entry.cumulativeNet),
                ChartEntry(year: entry.year, series: "Net Worth", value: entry.netWorth)
            ]
        }
    }

    private var selectedEntry: (year: Int, cumulativeNet: Double, netWorth: Double)? {
        guard let year = selectedYear else { return nil }
        return data.first(where: { $0.year == year })
    }

    private var latestRetention: String {
        guard let last = data.last, last.cumulativeNet > 0 else { return "" }
        let pct = (last.netWorth / last.cumulativeNet) * 100
        return String(format: "%.0f%% retained as wealth", pct)
    }

    private func shortYear(_ year: Int) -> String {
        "'\(String(format: "%02d", year % 100))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(chartData) { entry in
                    LineMark(
                        x: .value("Year", shortYear(entry.year)),
                        y: .value("Amount", entry.value)
                    )
                    .foregroundStyle(by: .value("Series", entry.series))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2))

                    PointMark(
                        x: .value("Year", shortYear(entry.year)),
                        y: .value("Amount", entry.value)
                    )
                    .foregroundStyle(by: .value("Series", entry.series))
                    .symbolSize(30)

                    if entry.series == "Net Worth" {
                        AreaMark(
                            x: .value("Year", shortYear(entry.year)),
                            yStart: .value("Min", 0),
                            yEnd: .value("Amount", entry.value)
                        )
                        .foregroundStyle(Color.green.opacity(0.08))
                        .interpolationMethod(.catmullRom)
                    }
                }

                if let selected = selectedEntry {
                    RuleMark(x: .value("Year", shortYear(selected.year)))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .fit)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(selected.year))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 6) {
                                    Circle().fill(Color.blue).frame(width: 6, height: 6)
                                    Text("Earned")
                                        .font(.caption2)
                                    Spacer()
                                    Text(selected.cumulativeNet.abbreviated)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.blue)
                                }
                                HStack(spacing: 6) {
                                    Circle().fill(Color.green).frame(width: 6, height: 6)
                                    Text("Net Worth")
                                        .font(.caption2)
                                    Spacer()
                                    Text(selected.netWorth.abbreviated)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.green)
                                }
                                let spent = selected.cumulativeNet - selected.netWorth
                                if selected.cumulativeNet > 0 {
                                    let efficiency = (selected.netWorth / selected.cumulativeNet) * 100
                                    let eColor: Color = efficiency > 100 ? .green : efficiency >= 50 ? .blue : efficiency >= 0 ? .orange : .red
                                    HStack(spacing: 6) {
                                        Circle().fill(eColor).frame(width: 6, height: 6)
                                        Text("Efficiency")
                                            .font(.caption2)
                                        Spacer()
                                        Text("\(String(format: "%.0f", efficiency))%")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(eColor)
                                    }
                                }
                            }
                            .padding(10)
                            .frame(minWidth: 160)
                            .background(Color(.systemBackground))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                }
            }
            .chartForegroundStyleScale([
                "Cumulative Net Income": Color.blue,
                "Net Worth": Color.green
            ])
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
                                    let fraction = xPosition / frame.width
                                    let index = Int(round(fraction * Double(data.count - 1)))
                                    let clampedIndex = max(0, min(data.count - 1, index))
                                    selectedYear = data[clampedIndex].year
                                }
                                .onEnded { _ in
                                    selectedYear = nil
                                }
                        )
                }
            }
            .frame(height: 240)
            .padding(.vertical, 8)
        }
    }
}

// MARK: - Row Views

struct W2RecordRow: View {
    let record: W2Record
    var allocatedExtraFederal: Double = 0
    var allocatedExtraState: Double = 0
    /// Equal share of other income (rental, dividends, etc.)
    var allocatedOtherIncome: Double = 0

    private var totalComp: Double {
        record.grossIncome + record.contribution401k + record.contributionHSA + record.otherPreTaxDeductions + allocatedOtherIncome
    }

    private var netIncome: Double {
        totalComp - record.totalWithheld - allocatedExtraFederal - allocatedExtraState
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(String(record.year))
                        .font(.subheadline.weight(.semibold))
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(record.owner)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    if record.federalWithheld > 0 {
                        Label("Fed: \(record.federalWithheld.abbreviated)", systemImage: "building.columns")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if record.stateWithheld > 0 {
                        Label("State: \(record.stateWithheld.abbreviated)", systemImage: "mappin")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                HStack(spacing: 10) {
                    if record.contribution401k > 0 {
                        Label("401k: \(record.contribution401k.abbreviated)", systemImage: "building.columns.fill")
                            .font(.caption)
                            .foregroundStyle(.indigo)
                    }
                    if record.contributionHSA > 0 {
                        Label("HSA: \(record.contributionHSA.abbreviated)", systemImage: "cross.case.fill")
                            .font(.caption)
                            .foregroundStyle(.teal)
                    }
                    Label("Payroll: \(record.payrollTax.abbreviated)", systemImage: "minus.circle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if allocatedOtherIncome > 0 {
                    Label("Other Inc: \(allocatedOtherIncome.abbreviated)", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.caption)
                        .foregroundStyle(.purple)
                }
                if allocatedExtraFederal != 0 || allocatedExtraState != 0 {
                    HStack(spacing: 10) {
                        if allocatedExtraFederal != 0 {
                            let isOwed = allocatedExtraFederal > 0
                            Label("\(isOwed ? "+Fed" : "Fed↩"): \(abs(allocatedExtraFederal).abbreviated)",
                                  systemImage: isOwed ? "arrow.up.circle" : "arrow.down.circle")
                                .font(.caption2)
                                .foregroundStyle(isOwed ? .orange : .green)
                        }
                        if allocatedExtraState != 0 {
                            let isOwed = allocatedExtraState > 0
                            Label("\(isOwed ? "+State" : "State↩"): \(abs(allocatedExtraState).abbreviated)",
                                  systemImage: isOwed ? "arrow.up.circle" : "arrow.down.circle")
                                .font(.caption2)
                                .foregroundStyle(isOwed ? .orange : .green)
                        }
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(totalComp.formatted(.currency(code: "USD")))
                    .font(.subheadline.weight(.medium))
                Text("Net: \(netIncome.abbreviated)")
                    .font(.caption2)
                    .foregroundStyle(.green)
                Text("W-2: \(record.grossIncome.abbreviated)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct IdentifiableInt: Identifiable {
    let id = UUID()
    let value: Int
}

struct TaxReturnRow: View {
    let taxReturn: TaxReturn
    var preTaxContributions: Double = 0
    var contrib401k: Double = 0
    var contribHSA: Double = 0
    var contribOther: Double = 0
    var w2FederalWithheld: Double = 0
    var w2StateWithheld: Double = 0

    private var totalComp: Double {
        taxReturn.grossIncome + preTaxContributions
    }

    private var correctedNet: Double {
        totalComp - taxReturn.totalTax
    }

    private var correctedRate: Double {
        totalComp > 0 ? (taxReturn.totalTax / totalComp) * 100 : 0
    }

    private var extraFederal: Double {
        taxReturn.federalTax - w2FederalWithheld
    }

    private var extraState: Double {
        taxReturn.stateTax - w2StateWithheld
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(String(taxReturn.year))
                        .font(.subheadline.weight(.semibold))
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(taxReturn.filingStatus.shortLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(Capsule())
                }
                if totalComp > 0 {
                    // Income breakdown
                    HStack(spacing: 10) {
                        Label("W-2: \(taxReturn.grossIncome.abbreviated)", systemImage: "dollarsign.circle")
                            .font(.caption)
                        if preTaxContributions > 0 {
                            Label("Pre-tax: \(preTaxContributions.abbreviated)", systemImage: "plus.circle")
                                .font(.caption)
                                .foregroundStyle(.indigo)
                        }
                    }
                    // Pre-tax detail
                    if contrib401k > 0 || contribHSA > 0 {
                        HStack(spacing: 10) {
                            if contrib401k > 0 {
                                Label("401k: \(contrib401k.abbreviated)", systemImage: "building.columns.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.indigo)
                            }
                            if contribHSA > 0 {
                                Label("HSA: \(contribHSA.abbreviated)", systemImage: "cross.case.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.teal)
                            }
                            if contribOther > 0 {
                                Label("Other: \(contribOther.abbreviated)", systemImage: "ellipsis.circle")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    // Tax
                    HStack(spacing: 10) {
                        Label("Total: \(totalComp.abbreviated)", systemImage: "sum")
                            .font(.caption)
                            .fontWeight(.medium)
                        Label("Tax: \(taxReturn.totalTax.abbreviated)", systemImage: "minus.circle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    // Extra fed/state at filing
                    if extraFederal != 0 || extraState != 0 {
                        HStack(spacing: 10) {
                            if extraFederal != 0 {
                                let label = extraFederal > 0 ? "Extra Fed" : "Fed Refund"
                                Label("\(label): \(abs(extraFederal).abbreviated)",
                                      systemImage: extraFederal > 0 ? "arrow.up.circle" : "arrow.down.circle")
                                    .font(.caption2)
                                    .foregroundStyle(extraFederal > 0 ? .orange : .green)
                            }
                            if extraState != 0 {
                                let label = extraState > 0 ? "Extra State" : "State Refund"
                                Label("\(label): \(abs(extraState).abbreviated)",
                                      systemImage: extraState > 0 ? "arrow.up.circle" : "arrow.down.circle")
                                    .font(.caption2)
                                    .foregroundStyle(extraState > 0 ? .orange : .green)
                            }
                        }
                    }
                } else {
                    HStack(spacing: 12) {
                        Label("Fed: \(taxReturn.federalTax.abbreviated)", systemImage: "building.columns")
                            .font(.caption)
                            .foregroundStyle(.red)
                        Label("State: \(taxReturn.stateTax.abbreviated)", systemImage: "mappin")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                if taxReturn.federalRefund != 0 || taxReturn.stateRefund != 0 {
                    HStack(spacing: 10) {
                        if taxReturn.federalRefund != 0 {
                            let isFedRefund = taxReturn.federalRefund > 0
                            Label("Fed \(isFedRefund ? "Refund" : "Owed"): \(abs(taxReturn.federalRefund).abbreviated)",
                                  systemImage: isFedRefund ? "arrow.down.circle" : "arrow.up.circle")
                                .font(.caption2)
                                .foregroundStyle(isFedRefund ? .green : .orange)
                        }
                        if taxReturn.stateRefund != 0 {
                            let isStateRefund = taxReturn.stateRefund > 0
                            Label("State \(isStateRefund ? "Refund" : "Owed"): \(abs(taxReturn.stateRefund).abbreviated)",
                                  systemImage: isStateRefund ? "arrow.down.circle" : "arrow.up.circle")
                                .font(.caption2)
                                .foregroundStyle(isStateRefund ? .green : .orange)
                        }
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if totalComp > 0 {
                    Text(totalComp.formatted(.currency(code: "USD")))
                        .font(.subheadline.weight(.medium))
                    Text("Net: \(correctedNet.abbreviated)")
                        .font(.caption2)
                        .foregroundStyle(.green)
                    Text("W-2: \(taxReturn.grossIncome.abbreviated) · \(String(format: "%.0f", correctedRate))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text(taxReturn.totalIncomeTax.formatted(.currency(code: "USD")))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.red)
                    Text("Income Tax")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
