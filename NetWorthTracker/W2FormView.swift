import SwiftUI
import SwiftData
import OSLog

private let financeLogger = Logger(subsystem: "com.vishal.NetWorthTracker", category: "finance")

// MARK: - W-2 Form (per person income + payroll taxes)

struct W2FormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \W2Record.year) private var existingRecords: [W2Record]
    @Query(sort: \TaxReturn.year) private var taxReturns: [TaxReturn]
    @Query(sort: \OtherIncome.year) private var otherIncomeRecords: [OtherIncome]

    var record: W2Record?
    var preSelectedYear: Int? = nil

    @State private var yearText = ""
    @State private var owner = ""
    @State private var grossText = ""
    @State private var federalWithheldText = ""
    @State private var stateWithheldText = ""
    @State private var ssTaxText = ""
    @State private var medicareTaxText = ""
    @State private var contribution401kText = ""
    @State private var contributionHSAText = ""
    @State private var otherPreTaxText = ""

    private var isEditing: Bool { record != nil }

    private var existingOwners: [String] {
        Array(Set(existingRecords.map(\.owner))).sorted()
    }

    private var isValid: Bool {
        Int(yearText) != nil &&
        !owner.trimmingCharacters(in: .whitespaces).isEmpty &&
        Double(grossText) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Basics") {
                    HStack {
                        Text("Year")
                        Spacer()
                        TextField("2024", text: $yearText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }

                    if !existingOwners.isEmpty && record == nil {
                        Picker("Owner", selection: $owner) {
                            Text("Select or type below").tag("")
                            ForEach(existingOwners, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                    }

                    TextField("Owner name", text: $owner)

                    dollarField("W-2 Gross (Box 1)", text: $grossText)
                }

                Section("Pre-Tax Deductions") {
                    dollarField("401k contribution", text: $contribution401kText)
                    dollarField("HSA contribution", text: $contributionHSAText)
                    dollarField("Other pre-tax", text: $otherPreTaxText)
                }

                Section("Taxes Withheld (from W-2)") {
                    dollarField("Federal income tax (Box 2)", text: $federalWithheldText)
                    dollarField("State income tax (Box 17)", text: $stateWithheldText)
                    dollarField("Social Security tax (Box 4)", text: $ssTaxText)
                    dollarField("Medicare tax (Box 6)", text: $medicareTaxText)
                }

                Section("Summary") {
                    let gross = Double(grossText) ?? 0
                    let k401 = Double(contribution401kText) ?? 0
                    let hsa = Double(contributionHSAText) ?? 0
                    let otherPre = Double(otherPreTaxText) ?? 0
                    let w2Comp = gross + k401 + hsa + otherPre
                    let fedW = Double(federalWithheldText) ?? 0
                    let stateW = Double(stateWithheldText) ?? 0
                    let payroll = (Double(ssTaxText) ?? 0) + (Double(medicareTaxText) ?? 0)
                    let totalWithheld = fedW + stateW + payroll

                    // Other income split equally
                    let yearVal = Int(yearText) ?? 0
                    let trOtherInc = taxReturns.first(where: { $0.year == yearVal })?.otherIncome ?? 0
                    let allW2sForYear = existingRecords.filter { $0.year == yearVal }
                    let personCount = max(1, Double(Set(allW2sForYear.map(\.owner)).count))
                    let myOtherInc = trOtherInc / personCount
                    let totalComp = w2Comp + myOtherInc

                    // Allocated refund/owed from joint return
                    let yearReturn = taxReturns.first(where: { $0.year == yearVal })
                    let otherW2s = existingRecords.filter { $0.year == yearVal && $0.id != record?.id }
                    let otherW2Comp = otherW2s.reduce(0.0) { $0 + $1.grossIncome + $1.contribution401k + $1.contributionHSA + $1.otherPreTaxDeductions }
                    let householdComp = otherW2Comp + w2Comp + trOtherInc
                    let otherFedWithheld = otherW2s.reduce(0.0) { $0 + $1.federalWithheld }
                    let otherStateWithheld = otherW2s.reduce(0.0) { $0 + $1.stateWithheld }
                    let actualFed = yearReturn?.actualFederalTax ?? (otherFedWithheld + fedW)
                    let actualState = yearReturn?.actualStateTax ?? (otherStateWithheld + stateW)
                    let share = householdComp > 0 ? totalComp / householdComp : 0
                    let allocFed = (actualFed * share) - fedW
                    let allocState = (actualState * share) - stateW
                    let totalTax = totalWithheld + allocFed + allocState
                    let netIncome = totalComp - totalTax

                    HStack {
                        Text("W-2 Gross (Box 1)")
                        Spacer()
                        Text(gross.formatted(.currency(code: "USD")))
                    }
                    if k401 > 0 || hsa > 0 || otherPre > 0 {
                        HStack {
                            Text("+ Pre-Tax Deductions")
                            Spacer()
                            Text((k401 + hsa + otherPre).formatted(.currency(code: "USD")))
                                .foregroundStyle(.indigo)
                        }
                    }
                    if myOtherInc > 0 {
                        HStack {
                            Text("+ Other Income (your share)")
                            Spacer()
                            Text(myOtherInc.formatted(.currency(code: "USD")))
                                .foregroundStyle(.purple)
                        }
                    }
                    HStack {
                        Text("Total Income")
                            .fontWeight(.semibold)
                        Spacer()
                        Text(totalComp.formatted(.currency(code: "USD")))
                            .fontWeight(.semibold)
                    }
                    Divider()
                    HStack {
                        Text("Federal Withheld")
                        Spacer()
                        Text(fedW.formatted(.currency(code: "USD")))
                            .foregroundStyle(.red)
                    }
                    HStack {
                        Text("State Withheld")
                        Spacer()
                        Text(stateW.formatted(.currency(code: "USD")))
                            .foregroundStyle(.red)
                    }
                    HStack {
                        Text("Payroll Taxes")
                        Spacer()
                        Text(payroll.formatted(.currency(code: "USD")))
                            .foregroundStyle(.red)
                    }
                    HStack {
                        Text("Total Withheld")
                            .fontWeight(.semibold)
                        Spacer()
                        Text(totalWithheld.formatted(.currency(code: "USD")))
                            .fontWeight(.semibold)
                            .foregroundStyle(.red)
                    }
                    if yearReturn != nil && (allocFed != 0 || allocState != 0) {
                        Divider()
                        if allocFed != 0 {
                            HStack {
                                Text(allocFed > 0 ? "Fed Owed (your share)" : "Fed Refund (your share)")
                                Spacer()
                                Text(abs(allocFed).formatted(.currency(code: "USD")))
                                    .foregroundStyle(allocFed > 0 ? .orange : .green)
                            }
                        }
                        if allocState != 0 {
                            HStack {
                                Text(allocState > 0 ? "State Owed (your share)" : "State Refund (your share)")
                                Spacer()
                                Text(abs(allocState).formatted(.currency(code: "USD")))
                                    .foregroundStyle(allocState > 0 ? .orange : .green)
                            }
                        }
                    }
                    Divider()
                    HStack {
                        Text("Total Taxes")
                            .fontWeight(.semibold)
                        Spacer()
                        Text(totalTax.formatted(.currency(code: "USD")))
                            .fontWeight(.semibold)
                            .foregroundStyle(.red)
                    }
                    HStack {
                        Text("Net Income")
                            .fontWeight(.semibold)
                        Spacer()
                        Text(netIncome.formatted(.currency(code: "USD")))
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)
                    }
                    if totalComp > 0 {
                        HStack {
                            Text("Effective Tax Rate")
                            Spacer()
                            Text("\(String(format: "%.1f", (totalTax / totalComp) * 100))%")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit W-2" : "New W-2")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Add") {
                        save()
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear {
                if let record {
                    yearText = String(record.year)
                    owner = record.owner
                    grossText = String(record.grossIncome)
                    federalWithheldText = record.federalWithheld == 0 ? "" : String(record.federalWithheld)
                    stateWithheldText = record.stateWithheld == 0 ? "" : String(record.stateWithheld)
                    ssTaxText = record.socialSecurityTax == 0 ? "" : String(record.socialSecurityTax)
                    medicareTaxText = record.medicareTax == 0 ? "" : String(record.medicareTax)
                    contribution401kText = record.contribution401k == 0 ? "" : String(record.contribution401k)
                    contributionHSAText = record.contributionHSA == 0 ? "" : String(record.contributionHSA)
                    otherPreTaxText = record.otherPreTaxDeductions == 0 ? "" : String(record.otherPreTaxDeductions)
                } else {
                    yearText = String(preSelectedYear ?? (Calendar.current.component(.year, from: Date()) - 1))
                }
            }
        }
    }

    private func dollarField(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer()
            HStack(spacing: 2) {
                Text("$")
                    .foregroundStyle(.secondary)
                TextField("0", text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
            }
        }
    }

    private func save() {
        guard let year = Int(yearText),
              let gross = Double(grossText) else { return }
        let trimmedOwner = owner.trimmingCharacters(in: .whitespaces)

        if let record {
            record.year = year
            record.owner = trimmedOwner
            record.grossIncome = gross
            record.federalWithheld = Double(federalWithheldText) ?? 0
            record.stateWithheld = Double(stateWithheldText) ?? 0
            record.socialSecurityTax = Double(ssTaxText) ?? 0
            record.medicareTax = Double(medicareTaxText) ?? 0
            record.contribution401k = Double(contribution401kText) ?? 0
            record.contributionHSA = Double(contributionHSAText) ?? 0
            record.otherPreTaxDeductions = Double(otherPreTaxText) ?? 0
        } else {
            let newRecord = W2Record(
                year: year, owner: trimmedOwner, grossIncome: gross,
                federalWithheld: Double(federalWithheldText) ?? 0,
                stateWithheld: Double(stateWithheldText) ?? 0,
                socialSecurityTax: Double(ssTaxText) ?? 0,
                medicareTax: Double(medicareTaxText) ?? 0,
                contribution401k: Double(contribution401kText) ?? 0,
                contributionHSA: Double(contributionHSAText) ?? 0,
                otherPreTaxDeductions: Double(otherPreTaxText) ?? 0
            )
            modelContext.insert(newRecord)
        }

        do {
            try modelContext.save()
        } catch {
            financeLogger.error("Failed to save W-2 record: \(error.localizedDescription)")
        }

        // Auto-create or update TaxReturn for this year
        autoUpdateTaxReturn(year: year)
    }

    private func autoUpdateTaxReturn(year: Int) {
        // Fetch directly from the model context so we get the latest state
        // (not the @Query snapshot, which can lag behind recent saves/edits).
        let descriptor = FetchDescriptor<W2Record>(predicate: #Predicate { $0.year == year })
        let allW2s = (try? modelContext.fetch(descriptor)) ?? []
        let totalGross = allW2s.reduce(0.0) { $0 + $1.grossIncome }
        let totalSS = allW2s.reduce(0.0) { $0 + $1.socialSecurityTax }
        let totalMedicare = allW2s.reduce(0.0) { $0 + $1.medicareTax }
        let totalFedWithheld = allW2s.reduce(0.0) { $0 + $1.federalWithheld }
        let totalStateWithheld = allW2s.reduce(0.0) { $0 + $1.stateWithheld }

        let trDescriptor = FetchDescriptor<TaxReturn>(predicate: #Predicate { $0.year == year })
        let existing = (try? modelContext.fetch(trDescriptor)) ?? []

        if let taxReturn = existing.first {
            // Always sync payroll taxes (user rarely edits these on the return)
            taxReturn.socialSecurityTax = totalSS
            taxReturn.medicareTax = totalMedicare

            // Sync gross income always — the W-2 is the source of truth for
            // employment income. (If the user manually overrode the TaxReturn
            // gross with a different number, editing a W-2 will correctly
            // push the aggregate back.)
            taxReturn.grossIncome = totalGross

            // For federal/state: only auto-raise if the current value is less
            // than the W-2 withheld total. Never lower a larger manually-entered
            // value — the user might have entered the actual tax liability
            // (not withholding).
            if taxReturn.federalTax < totalFedWithheld {
                taxReturn.federalTax = totalFedWithheld
            }
            if taxReturn.stateTax < totalStateWithheld {
                taxReturn.stateTax = totalStateWithheld
            }
        } else {
            let newReturn = TaxReturn(
                year: year,
                filingStatus: allW2s.count > 1 ? .marriedJoint : .single,
                grossIncome: totalGross,
                federalTax: totalFedWithheld,
                stateTax: totalStateWithheld,
                socialSecurityTax: totalSS,
                medicareTax: totalMedicare
            )
            modelContext.insert(newReturn)
        }

        try? modelContext.save()
    }
}

// MARK: - Tax Return Form (household-level income taxes)

struct TaxReturnFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \W2Record.year) private var w2Records: [W2Record]
    @Query(sort: \OtherIncome.year) private var otherIncomeRecords: [OtherIncome]

    var taxReturn: TaxReturn?
    var preSelectedYear: Int? = nil

    @State private var yearText = ""
    @State private var filingStatus: FilingStatus = .marriedJoint
    @State private var grossText = ""
    @State private var otherIncText = ""
    @State private var federalText = ""
    @State private var stateText = ""
    @State private var localText = ""
    @State private var ssText = ""
    @State private var medicareText = ""
    @State private var otherText = ""
    @State private var deductionsText = ""
    @State private var federalRefundText = ""
    @State private var stateRefundText = ""

    private var isEditing: Bool { taxReturn != nil }

    private var isValid: Bool {
        Int(yearText) != nil
    }

    private var gross: Double { Double(grossText) ?? 0 }
    private var otherInc: Double { Double(otherIncText) ?? 0 }
    private var federal: Double { Double(federalText) ?? 0 }
    private var state: Double { Double(stateText) ?? 0 }
    private var local: Double { Double(localText) ?? 0 }
    private var ss: Double { Double(ssText) ?? 0 }
    private var medicare: Double { Double(medicareText) ?? 0 }
    private var other: Double { Double(otherText) ?? 0 }
    private var deductions: Double { Double(deductionsText) ?? 0 }
    private var federalRefund: Double { Double(federalRefundText) ?? 0 }
    private var stateRefund: Double { Double(stateRefundText) ?? 0 }
    private var actualFederal: Double { federal - federalRefund }
    private var actualState: Double { state - stateRefund }
    private var totalTax: Double { actualFederal + actualState + local + ss + medicare + other }
    private var net: Double { totalComp - totalTax }

    /// Sum W-2 gross incomes for the entered year to pre-fill
    private var w2GrossForYear: Double {
        guard let year = Int(yearText) else { return 0 }
        return w2Records.filter { $0.year == year }.reduce(0) { $0 + $1.grossIncome }
    }

    private var w2PayrollForYear: (ss: Double, medicare: Double) {
        guard let year = Int(yearText) else { return (0, 0) }
        let yearRecords = w2Records.filter { $0.year == year }
        return (
            ss: yearRecords.reduce(0) { $0 + $1.socialSecurityTax },
            medicare: yearRecords.reduce(0) { $0 + $1.medicareTax }
        )
    }

    private var w2PreTaxForYear: Double {
        guard let year = Int(yearText) else { return 0 }
        return w2Records.filter { $0.year == year }.reduce(0) { $0 + $1.totalPreTaxDeductions }
    }

    private var otherIncForYear: Double {
        guard let year = Int(yearText) else { return 0 }
        return otherIncomeRecords.filter { $0.year == year }.reduce(0) { $0 + $1.amount }
    }

    private var totalComp: Double { gross + w2PreTaxForYear + otherInc }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tax Year") {
                    HStack {
                        Text("Year")
                        Spacer()
                        TextField("2024", text: $yearText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }

                    Picker("Filing Status", selection: $filingStatus) {
                        ForEach(FilingStatus.allCases, id: \.self) { status in
                            Text(status.rawValue).tag(status)
                        }
                    }
                }

                Section(header: HStack {
                    Text("Income")
                    Spacer()
                    if w2GrossForYear > 0 && grossText.isEmpty {
                        Button("Use W-2 totals") {
                            grossText = String(w2GrossForYear)
                            let payroll = w2PayrollForYear
                            ssText = String(payroll.ss)
                            medicareText = String(payroll.medicare)
                        }
                        .font(.caption)
                    }
                }) {
                    dollarField("W-2 Income", text: $grossText)
                    dollarField("Other Income", text: $otherIncText)
                    dollarField("Deductions (standard/itemized)", text: $deductionsText)
                }

                Section("Taxes Paid") {
                    dollarField("Federal income tax", text: $federalText)
                    dollarField("State income tax", text: $stateText)
                    dollarField("Local tax", text: $localText)
                    dollarField("Social Security tax", text: $ssText)
                    dollarField("Medicare tax", text: $medicareText)
                    dollarField("Other taxes", text: $otherText)
                }

                Section("Refund / Owed") {
                    HStack {
                        Text("Federal")
                            .font(.subheadline)
                        Spacer()
                        HStack(spacing: 2) {
                            Text("$").foregroundStyle(.secondary)
                            TextField("0", text: $federalRefundText)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 120)
                        }
                    }
                    HStack {
                        Text("State")
                            .font(.subheadline)
                        Spacer()
                        HStack(spacing: 2) {
                            Text("$").foregroundStyle(.secondary)
                            TextField("0", text: $stateRefundText)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 120)
                        }
                    }
                    Text("Positive = refund, negative = owed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Summary") {
                    summaryRow("W-2 Income", value: gross, color: .primary)
                    if w2PreTaxForYear > 0 {
                        summaryRow("+ Pre-Tax (401k, HSA)", value: w2PreTaxForYear, color: .indigo)
                    }
                    if otherInc > 0 {
                        summaryRow("+ Other Income", value: otherInc, color: .purple)
                    }
                    HStack {
                        Text("Total Income").fontWeight(.semibold)
                        Spacer()
                        Text(totalComp.formatted(.currency(code: "USD")))
                            .fontWeight(.semibold)
                    }
                    if deductions > 0 {
                        summaryRow("Deductions", value: deductions, color: .secondary)
                    }
                    Divider()
                    summaryRow("Federal Withheld", value: federal, color: .red)
                    if federalRefund != 0 {
                        summaryRow(federalRefund > 0 ? "Federal Refund" : "Federal Owed",
                                   value: abs(federalRefund), color: federalRefund > 0 ? .green : .orange)
                        summaryRow("Actual Federal", value: actualFederal, color: .red)
                    }
                    summaryRow("State Withheld", value: state, color: .red)
                    if stateRefund != 0 {
                        summaryRow(stateRefund > 0 ? "State Refund" : "State Owed",
                                   value: abs(stateRefund), color: stateRefund > 0 ? .green : .orange)
                        summaryRow("Actual State", value: actualState, color: .red)
                    }
                    if local > 0 { summaryRow("Local Tax", value: local, color: .red) }
                    summaryRow("Social Security", value: ss, color: .red)
                    summaryRow("Medicare", value: medicare, color: .red)
                    if other > 0 { summaryRow("Other Tax", value: other, color: .red) }
                    Divider()
                    HStack {
                        Text("Total Tax").fontWeight(.semibold)
                        Spacer()
                        Text(totalTax.formatted(.currency(code: "USD")))
                            .fontWeight(.semibold)
                            .foregroundStyle(.red)
                    }
                    HStack {
                        Text("Net Income").fontWeight(.semibold)
                        Spacer()
                        Text(net.formatted(.currency(code: "USD")))
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)
                    }
                    if totalComp > 0 {
                        HStack {
                            Text("Effective Tax Rate")
                            Spacer()
                            Text("\(String(format: "%.1f", (totalTax / totalComp) * 100))%")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Tax Return" : "New Tax Return")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Add") {
                        save()
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear {
                if let t = taxReturn {
                    yearText = String(t.year)
                    filingStatus = t.filingStatus
                    grossText = t.grossIncome == 0 ? "" : String(t.grossIncome)
                    otherIncText = t.otherIncome == 0 ? "" : String(t.otherIncome)
                    federalText = t.federalTax == 0 ? "" : String(t.federalTax)
                    stateText = t.stateTax == 0 ? "" : String(t.stateTax)
                    localText = t.localTax == 0 ? "" : String(t.localTax)
                    ssText = t.socialSecurityTax == 0 ? "" : String(t.socialSecurityTax)
                    medicareText = t.medicareTax == 0 ? "" : String(t.medicareTax)
                    otherText = t.otherTax == 0 ? "" : String(t.otherTax)
                    deductionsText = t.deductions == 0 ? "" : String(t.deductions)
                    federalRefundText = t.federalRefund == 0 ? "" : String(t.federalRefund)
                    stateRefundText = t.stateRefund == 0 ? "" : String(t.stateRefund)
                } else {
                    let prevYear = preSelectedYear ?? (Calendar.current.component(.year, from: Date()) - 1)
                    yearText = String(prevYear)
                    // Auto-populate from W-2s for this year
                    let yearW2s = w2Records.filter { $0.year == prevYear }
                    if !yearW2s.isEmpty {
                        let totalGross = yearW2s.reduce(0.0) { $0 + $1.grossIncome }
                        let totalSS = yearW2s.reduce(0.0) { $0 + $1.socialSecurityTax }
                        let totalMedicare = yearW2s.reduce(0.0) { $0 + $1.medicareTax }
                        grossText = String(totalGross)
                        ssText = String(totalSS)
                        medicareText = String(totalMedicare)
                        if yearW2s.count > 1 {
                            filingStatus = .marriedJoint
                        }
                    }
                    let yearOtherInc = otherIncomeRecords.filter { $0.year == prevYear }.reduce(0.0) { $0 + $1.amount }
                    if yearOtherInc > 0 { otherIncText = String(yearOtherInc) }
                }
            }
        }
    }

    private func dollarField(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer()
            HStack(spacing: 2) {
                Text("$")
                    .foregroundStyle(.secondary)
                TextField("0", text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
            }
        }
    }

    private func summaryRow(_ title: String, value: Double, color: Color) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.formatted(.currency(code: "USD")))
                .foregroundStyle(color)
        }
    }

    private func save() {
        guard let year = Int(yearText) else { return }

        if let t = taxReturn {
            t.year = year
            t.filingStatus = filingStatus
            t.grossIncome = gross
            t.federalTax = federal
            t.stateTax = state
            t.localTax = local
            t.socialSecurityTax = ss
            t.medicareTax = medicare
            t.otherTax = other
            t.deductions = deductions
            t.otherIncome = otherInc
            t.federalRefund = federalRefund
            t.stateRefund = stateRefund
        } else {
            let newReturn = TaxReturn(
                year: year, filingStatus: filingStatus,
                grossIncome: gross,
                federalTax: federal, stateTax: state,
                localTax: local, socialSecurityTax: ss,
                medicareTax: medicare, otherTax: other,
                deductions: deductions, otherIncome: otherInc,
                federalRefund: federalRefund, stateRefund: stateRefund
            )
            modelContext.insert(newReturn)
        }

        do {
            try modelContext.save()
        } catch {
            financeLogger.error("Failed to save tax return: \(error.localizedDescription)")
        }
    }
}


// MARK: - Other Income Form

struct OtherIncomeFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    var income: OtherIncome?
    var preSelectedYear: Int? = nil

    @State private var yearText = ""
    @State private var category: OtherIncomeCategory = .rentalIncome
    @State private var amountText = ""
    @State private var note = ""

    private var isEditing: Bool { income != nil }

    private var isValid: Bool {
        Int(yearText) != nil && Double(amountText) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    HStack {
                        Text("Year")
                        Spacer()
                        TextField("2024", text: $yearText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }

                    Picker("Category", selection: $category) {
                        ForEach(OtherIncomeCategory.allCases, id: \.self) { cat in
                            Text("\(cat.emoji) \(cat.rawValue)").tag(cat)
                        }
                    }

                    HStack {
                        Text("Amount")
                            .font(.subheadline)
                        Spacer()
                        HStack(spacing: 2) {
                            Text("$").foregroundStyle(.secondary)
                            TextField("0", text: $amountText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 120)
                        }
                    }

                    TextField("Note (optional)", text: $note)
                }
            }
            .navigationTitle(isEditing ? "Edit Income" : "Add Other Income")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Add") {
                        save()
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear {
                if let income {
                    yearText = String(income.year)
                    category = income.category
                    amountText = String(income.amount)
                    note = income.note
                } else {
                    yearText = String(preSelectedYear ?? (Calendar.current.component(.year, from: Date()) - 1))
                }
            }
        }
    }

    private func save() {
        guard let year = Int(yearText),
              let amount = Double(amountText) else {
            return
        }

        if let income {
            income.year = year
            income.category = category
            income.amount = amount
            income.note = note
        } else {
            let newIncome = OtherIncome(year: year, category: category, amount: amount, note: note)
            modelContext.insert(newIncome)
        }

        do {
            try modelContext.save()
        } catch {
            financeLogger.error("Failed to save other income: \(error.localizedDescription)")
        }
    }
}
