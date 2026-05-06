import Foundation
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct AccountsCSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .plainText] }

    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        
        // Try multiple encodings and handle BOM
        var text: String?
        
        // Try UTF-8 with BOM removed
        if let utf8Text = String(data: data, encoding: .utf8) {
            // Remove UTF-8 BOM if present (EF BB BF)
            text = utf8Text.hasPrefix("\u{FEFF}") ? String(utf8Text.dropFirst()) : utf8Text
        }
        // Fallback to UTF-16
        else if let utf16Text = String(data: data, encoding: .utf16) {
            text = utf16Text.hasPrefix("\u{FEFF}") ? String(utf16Text.dropFirst()) : utf16Text
        }
        // Fallback to Windows-1252/Latin1
        else if let latin1Text = String(data: data, encoding: .windowsCP1252) {
            text = latin1Text
        }
        
        guard let finalText = text else {
            throw CocoaError(.fileReadCorruptFile)
        }
        
        self.text = finalText
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = Data(text.utf8)
        return .init(regularFileWithContents: data)
    }
}

enum AccountsCSVCodec {
    static let headers = [
        "account_name",
        "owner",
        "category",
        "down_payment",
        "snapshot_date",
        "balance",
        "linked_liabilities",
        "contribution",
        "payment",
        "extra_principal",
        "property_tax",
        "bought",
        "sold",
        "property_subtype",
        "other_costs"
    ]

    static let legacyHeaders = [
        "account_name",
        "category",
        "principal",
        "snapshot_date",
        "balance"
    ]

    static let w2Headers = [
        "w2_year",
        "w2_owner",
        "w2_gross_income",
        "w2_federal_withheld",
        "w2_state_withheld",
        "w2_social_security_tax",
        "w2_medicare_tax",
        "w2_401k_contribution",
        "w2_hsa_contribution",
        "w2_other_pretax_deductions"
    ]

    static let taxReturnHeaders = [
        "tr_year",
        "tr_filing_status",
        "tr_gross_income",
        "tr_other_income",
        "tr_federal_tax",
        "tr_state_tax",
        "tr_local_tax",
        "tr_social_security_tax",
        "tr_medicare_tax",
        "tr_other_tax",
        "tr_deductions",
        "tr_federal_refund",
        "tr_state_refund"
    ]

    static let otherIncomeHeaders = [
        "oi_year",
        "oi_category",
        "oi_amount",
        "oi_note"
    ]

    static func export(accounts: [Account], w2Records: [W2Record] = [], taxReturns: [TaxReturn] = [], otherIncomes: [OtherIncome] = []) -> String {
        var rows: [String] = []

        // Accounts section
        rows.append(headers.joined(separator: ","))
        for account in accounts.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            // Resolve linked liability IDs to "name|category" pairs
            let linkedNames = account.linkedLiabilityIdList.compactMap { id in
                accounts.first(where: { $0.id == id })
            }.map { "\($0.name)|\($0.category.rawValue)" }.joined(separator: ";")

            for snapshot in account.sortedSnapshots {
                let subtypeCell = account.category == .property ? account.resolvedPropertySubtype.rawValue : ""
                // Only emit a down-payment value for categories that use it.
                // Investment accounts, cash, liabilities → empty cell.
                let downPaymentCell = account.category.showsPrincipalField
                    ? String(account.principal)
                    : ""
                rows.append([
                    account.name,
                    account.owner,
                    account.category.rawValue,
                    downPaymentCell,
                    isoDateString(snapshot.date),
                    String(snapshot.balance),
                    linkedNames,
                    String(snapshot.contribution),
                    String(snapshot.payment),
                    String(snapshot.extraPrincipal),
                    String(snapshot.propertyTax),
                    String(snapshot.bought),
                    String(snapshot.sold),
                    subtypeCell,
                    String(snapshot.otherCosts)
                ].map(escape).joined(separator: ","))
            }
        }

        // W-2 section
        if !w2Records.isEmpty {
            rows.append("")
            rows.append(w2Headers.joined(separator: ","))
            for record in w2Records.sorted(by: { $0.year < $1.year }) {
                rows.append([
                    String(record.year),
                    record.owner,
                    String(record.grossIncome),
                    String(record.federalWithheld),
                    String(record.stateWithheld),
                    String(record.socialSecurityTax),
                    String(record.medicareTax),
                    String(record.contribution401k),
                    String(record.contributionHSA),
                    String(record.otherPreTaxDeductions)
                ].map(escape).joined(separator: ","))
            }
        }

        // Tax Return section
        if !taxReturns.isEmpty {
            rows.append("")
            rows.append(taxReturnHeaders.joined(separator: ","))
            for tr in taxReturns.sorted(by: { $0.year < $1.year }) {
                rows.append([
                    String(tr.year),
                    tr.filingStatus.rawValue,
                    String(tr.grossIncome),
                    String(tr.otherIncome),
                    String(tr.federalTax),
                    String(tr.stateTax),
                    String(tr.localTax),
                    String(tr.socialSecurityTax),
                    String(tr.medicareTax),
                    String(tr.otherTax),
                    String(tr.deductions),
                    String(tr.federalRefund),
                    String(tr.stateRefund)
                ].map(escape).joined(separator: ","))
            }
        }

        // Other Income section
        if !otherIncomes.isEmpty {
            rows.append("")
            rows.append(otherIncomeHeaders.joined(separator: ","))
            for inc in otherIncomes.sorted(by: { $0.year < $1.year }) {
                rows.append([
                    String(inc.year),
                    inc.category.rawValue,
                    String(inc.amount),
                    inc.note
                ].map(escape).joined(separator: ","))
            }
        }

        return rows.joined(separator: "\n")
    }

    static func exportFileURL(accounts: [Account], w2Records: [W2Record] = [], taxReturns: [TaxReturn] = [], otherIncomes: [OtherIncome] = []) throws -> URL {
        let csvText = export(accounts: accounts, w2Records: w2Records, taxReturns: taxReturns, otherIncomes: otherIncomes)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("NetWorthTracker-Export")
            .appendingPathExtension("csv")

        try csvText.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    private static func isoDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone.current
        return formatter.string(from: date)
    }

    static func `import`(csvText: String, into modelContext: ModelContext) throws -> Int {
        let rows = parse(csvText)
        guard !rows.isEmpty else { return 0 }

        var importedCount = 0
        var currentSection: String = "unknown"
        var sectionHeaders: [String] = []

        for row in rows {
            // Skip empty rows
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                continue
            }

            // Trim trailing empty fields and normalize for header detection
            let trimmedRow = row.map(normalizeHeader).reversed().drop(while: { $0.isEmpty }).reversed()
            let normalized = Array(trimmedRow)

            // Detect section by checking if first cell matches a known header start
            let firstCell = normalized.first ?? ""

            if firstCell == "account_name" {
                currentSection = "accounts"
                sectionHeaders = normalized.count >= headers.count ? headers :
                                 (normalized.count >= legacyHeaders.count ? legacyHeaders : normalized)
                continue
            } else if firstCell == "w2_year" {
                currentSection = "w2"
                sectionHeaders = w2Headers
                continue
            } else if firstCell == "tr_year" {
                currentSection = "taxreturn"
                sectionHeaders = taxReturnHeaders
                continue
            } else if firstCell == "oi_year" {
                currentSection = "otherincome"
                sectionHeaders = otherIncomeHeaders
                continue
            }

            // Parse data rows based on current section
            switch currentSection {
            case "accounts":
                if importAccountRow(row, headers: sectionHeaders, into: modelContext) {
                    importedCount += 1
                }
            case "w2":
                if importW2Row(row, into: modelContext) {
                    importedCount += 1
                }
            case "taxreturn":
                if importTaxReturnRow(row, into: modelContext) {
                    importedCount += 1
                }
            case "otherincome":
                if importOtherIncomeRow(row, into: modelContext) {
                    importedCount += 1
                }
            default:
                continue
            }
        }

        try modelContext.save()

        // Resolve linked liabilities after all accounts exist
        resolveLinkedLiabilities(in: modelContext)

        return importedCount
    }

    /// Stores pending linked liability info: account name -> "liabilityName|category;..." 
    private static var pendingLinks: [String: String] = [:]

    private static func importAccountRow(_ row: [String], headers sectionHeaders: [String], into modelContext: ModelContext) -> Bool {
        let hasOwner = sectionHeaders == self.headers || sectionHeaders.count >= 7
        let minCols = hasOwner ? 6 : legacyHeaders.count
        guard row.count >= minCols else { return false }

        let name: String
        let owner: String
        let categoryRaw: String
        let principalText: String
        let dateText: String
        let balanceText: String
        let linkedText: String

        // Optional flow fields (added later). Default to 0 when absent.
        var contribution: Double = 0
        var payment: Double = 0
        var extraPrincipal: Double = 0
        var propertyTax: Double = 0
        var otherCosts: Double = 0
        var bought: Double = 0
        var sold: Double = 0

        if hasOwner {
            name = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
            owner = row[1].trimmingCharacters(in: .whitespacesAndNewlines)
            categoryRaw = row[2].trimmingCharacters(in: .whitespacesAndNewlines)
            principalText = row[3].trimmingCharacters(in: .whitespacesAndNewlines)
            dateText = row[4].trimmingCharacters(in: .whitespacesAndNewlines)
            balanceText = row[5].trimmingCharacters(in: .whitespacesAndNewlines)
            linkedText = row.count > 6 ? row[6].trimmingCharacters(in: .whitespacesAndNewlines) : ""

            // Flow fields at columns 7-12, property_subtype at 13, other_costs at 14
            func parseCol(_ idx: Int) -> Double {
                guard row.count > idx else { return 0 }
                return Double(row[idx].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            }
            contribution = parseCol(7)
            payment = parseCol(8)
            extraPrincipal = parseCol(9)
            propertyTax = parseCol(10)
            bought = parseCol(11)
            sold = parseCol(12)
            otherCosts = parseCol(14)
        } else {
            name = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
            owner = ""
            categoryRaw = row[1].trimmingCharacters(in: .whitespacesAndNewlines)
            principalText = row[2].trimmingCharacters(in: .whitespacesAndNewlines)
            dateText = row[3].trimmingCharacters(in: .whitespacesAndNewlines)
            balanceText = row[4].trimmingCharacters(in: .whitespacesAndNewlines)
            linkedText = ""
        }

        guard !name.isEmpty,
              let category = AccountCategory(rawValue: categoryRaw),
              let finalDate = parseDate(dateText),
              let balance = Double(balanceText) else {
            return false
        }

        // Principal is required only for categories that use it (assets).
        // Liabilities like mortgage / loan / HELOC may have empty or ignored principal.
        let storedPrincipal: Double
        if category.showsPrincipalField {
            guard let principalParsed = Double(principalText) else { return false }
            storedPrincipal = principalParsed
        } else {
            storedPrincipal = 0
        }

        let propertySubtypeRaw: String = {
            guard category == .property else { return "" }
            let raw = row.count > 13 ? row[13].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return PropertySubtype(rawValue: raw)?.rawValue ?? PropertySubtype.primary.rawValue
        }()

        var existingAccounts = (try? modelContext.fetch(FetchDescriptor<Account>())) ?? []

        let account = existingAccounts.first(where: {
            $0.name == name && $0.category == category
        }) ?? {
            let newAccount = Account(
                name: name,
                balance: balance,
                category: category,
                principal: storedPrincipal,
                owner: owner,
                date: finalDate,
                propertySubtypeRaw: propertySubtypeRaw
            )
            modelContext.insert(newAccount)
            existingAccounts.append(newAccount)
            return newAccount
        }()

        account.name = name
        account.owner = owner
        account.category = category
        account.principal = storedPrincipal
        account.propertySubtypeRaw = propertySubtypeRaw

        if let existingSnapshot = account.sortedSnapshots.first(where: {
            Calendar.current.isDate($0.date, inSameDayAs: finalDate)
        }) {
            existingSnapshot.balance = balance
            existingSnapshot.date = finalDate
            existingSnapshot.contribution = contribution
            existingSnapshot.payment = payment
            existingSnapshot.extraPrincipal = extraPrincipal
            existingSnapshot.propertyTax = propertyTax
            existingSnapshot.otherCosts = otherCosts
            existingSnapshot.bought = bought
            existingSnapshot.sold = sold
        } else {
            account.addSnapshot(
                balance: balance,
                date: finalDate,
                contribution: contribution,
                payment: payment,
                extraPrincipal: extraPrincipal,
                propertyTax: propertyTax,
                otherCosts: otherCosts,
                bought: bought,
                sold: sold
            )
        }

        // Store linked liability info for post-import resolution
        if !linkedText.isEmpty {
            pendingLinks["\(name)|\(categoryRaw)"] = linkedText
        }

        return true
    }

    /// Resolve linked liabilities after all accounts are imported
    static func resolveLinkedLiabilities(in modelContext: ModelContext) {
        guard !pendingLinks.isEmpty else { return }
        let allAccounts = (try? modelContext.fetch(FetchDescriptor<Account>())) ?? []

        for (assetKey, linkedText) in pendingLinks {
            let parts = assetKey.split(separator: "|").map(String.init)
            guard parts.count == 2,
                  let asset = allAccounts.first(where: { $0.name == parts[0] && $0.category.rawValue == parts[1] }) else { continue }

            let liabilityIds: [UUID] = linkedText.split(separator: ";").compactMap { pair in
                let pairParts = pair.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                guard pairParts.count == 2 else { return nil }
                return allAccounts.first(where: { $0.name == pairParts[0] && $0.category.rawValue == pairParts[1] })?.id
            }

            if !liabilityIds.isEmpty {
                asset.setLinkedLiabilities(liabilityIds)
                asset.linkedLiability = allAccounts.first(where: { $0.id == liabilityIds.first })
            }
        }

        pendingLinks = [:]
        try? modelContext.save()
    }

    private static func importW2Row(_ row: [String], into modelContext: ModelContext) -> Bool {
        guard row.count >= 3 else { return false }

        let yearText = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let owner = row[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let grossText = row[2].trimmingCharacters(in: .whitespacesAndNewlines)

        guard let year = Int(yearText),
              let gross = Double(grossText) else { return false }

        // New format (10 cols): year, owner, gross, fedWithheld, stateWithheld, ss, medicare, 401k, hsa, other
        // Old format (8 cols): year, owner, gross, ss, medicare, 401k, hsa, other
        let hasWithholding = row.count >= 10
        let fedWithheld: Double
        let stateWithheld: Double
        let ss: Double
        let medicare: Double
        let contrib401k: Double
        let contribHSA: Double
        let otherPreTax: Double

        if hasWithholding {
            fedWithheld = Double(row[3].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            stateWithheld = Double(row[4].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            ss = Double(row[5].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            medicare = Double(row[6].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            contrib401k = Double(row[7].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            contribHSA = Double(row[8].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            otherPreTax = Double(row[9].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        } else {
            fedWithheld = 0
            stateWithheld = 0
            ss = row.count > 3 ? (Double(row[3].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
            medicare = row.count > 4 ? (Double(row[4].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
            contrib401k = row.count > 5 ? (Double(row[5].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
            contribHSA = row.count > 6 ? (Double(row[6].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
            otherPreTax = row.count > 7 ? (Double(row[7].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
        }

        let existing = (try? modelContext.fetch(FetchDescriptor<W2Record>())) ?? []
        // Match by year + owner + gross to support multiple W-2s per person per year (different employers)
        if let record = existing.first(where: { $0.year == year && $0.owner == owner && abs($0.grossIncome - gross) < 0.01 }) {
            record.federalWithheld = fedWithheld
            record.stateWithheld = stateWithheld
            record.socialSecurityTax = ss
            record.medicareTax = medicare
            record.contribution401k = contrib401k
            record.contributionHSA = contribHSA
            record.otherPreTaxDeductions = otherPreTax
        } else {
            modelContext.insert(W2Record(year: year, owner: owner, grossIncome: gross,
                                        federalWithheld: fedWithheld, stateWithheld: stateWithheld,
                                        socialSecurityTax: ss, medicareTax: medicare,
                                        contribution401k: contrib401k, contributionHSA: contribHSA,
                                        otherPreTaxDeductions: otherPreTax))
        }
        return true
    }

    private static func importTaxReturnRow(_ row: [String], into modelContext: ModelContext) -> Bool {
        guard row.count >= 10 else { return false }

        let yearText = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let statusRaw = row[1].trimmingCharacters(in: .whitespacesAndNewlines)

        guard let year = Int(yearText) else { return false }
        let filingStatus = FilingStatus(rawValue: statusRaw) ?? .marriedJoint

        let grossIncome = Double(row[2].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        // New format has otherIncome at index 3, shifting everything else by 1
        let hasOtherIncome = row.count >= 13
        let otherIncomeVal: Double
        let federal: Double
        let state: Double
        let local: Double
        let ss: Double
        let medicare: Double
        let other: Double
        let deductions: Double
        let fedRefund: Double
        let stateRefund: Double

        if hasOtherIncome {
            otherIncomeVal = Double(row[3].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            federal = Double(row[4].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            state = Double(row[5].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            local = Double(row[6].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            ss = Double(row[7].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            medicare = Double(row[8].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            other = Double(row[9].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            deductions = Double(row[10].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            fedRefund = row.count > 11 ? (Double(row[11].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
            stateRefund = row.count > 12 ? (Double(row[12].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
        } else {
            otherIncomeVal = 0
            federal = Double(row[3].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            state = Double(row[4].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            local = Double(row[5].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            ss = Double(row[6].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            medicare = Double(row[7].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            other = Double(row[8].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            deductions = row.count > 9 ? (Double(row[9].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
            fedRefund = row.count > 10 ? (Double(row[10].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
            stateRefund = row.count > 11 ? (Double(row[11].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) : 0
        }

        let existing = (try? modelContext.fetch(FetchDescriptor<TaxReturn>())) ?? []
        if let tr = existing.first(where: { $0.year == year }) {
            tr.filingStatus = filingStatus
            tr.grossIncome = grossIncome
            tr.otherIncome = otherIncomeVal
            tr.federalTax = federal
            tr.stateTax = state
            tr.localTax = local
            tr.socialSecurityTax = ss
            tr.medicareTax = medicare
            tr.otherTax = other
            tr.deductions = deductions
            tr.federalRefund = fedRefund
            tr.stateRefund = stateRefund
        } else {
            modelContext.insert(TaxReturn(year: year, filingStatus: filingStatus, grossIncome: grossIncome,
                                         federalTax: federal, stateTax: state, localTax: local,
                                         socialSecurityTax: ss, medicareTax: medicare, otherTax: other,
                                         deductions: deductions, otherIncome: otherIncomeVal,
                                         federalRefund: fedRefund, stateRefund: stateRefund))
        }
        return true
    }

    private static func importOtherIncomeRow(_ row: [String], into modelContext: ModelContext) -> Bool {
        guard row.count >= 3 else { return false }

        let yearText = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let categoryRaw = row[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let amountText = row[2].trimmingCharacters(in: .whitespacesAndNewlines)

        guard let year = Int(yearText),
              let amount = Double(amountText) else { return false }

        let category = OtherIncomeCategory(rawValue: categoryRaw) ?? .other
        let note = row.count > 3 ? row[3].trimmingCharacters(in: .whitespacesAndNewlines) : ""

        let existing = (try? modelContext.fetch(FetchDescriptor<OtherIncome>())) ?? []
        if let inc = existing.first(where: { $0.year == year && $0.category == category && $0.note == note }) {
            inc.amount = amount
        } else {
            modelContext.insert(OtherIncome(year: year, category: category, amount: amount, note: note))
        }
        return true
    }

    private static func parseDate(_ dateText: String) -> Date? {
        let parts = dateText.split(separator: "/").map(String.init)
        if parts.count == 3,
           let month = Int(parts[0]),
           let day = Int(parts[1]),
           var year = Int(parts[2]) {
            if year < 100 { year = year <= 50 ? 2000 + year : 1900 + year }
            var components = DateComponents()
            components.year = year; components.month = month; components.day = day; components.hour = 12
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone.current
            return calendar.date(from: components)
        }

        let isoParts = dateText.split(separator: "-").map(String.init)
        if isoParts.count == 3,
           let year = Int(isoParts[0]),
           let month = Int(isoParts[1]),
           let day = Int(isoParts[2]) {
            var components = DateComponents()
            components.year = year; components.month = month; components.day = day; components.hour = 12
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone.current
            return calendar.date(from: components)
        }

        return nil
    }

    private nonisolated static func escape(_ field: String) -> String {
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    private nonisolated static func normalizeHeader(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private nonisolated static func parse(_ csvText: String) -> [[String]] {
        // First, normalize line endings to just \n
        let normalizedText = csvText.replacingOccurrences(of: "\r\n", with: "\n")
                                     .replacingOccurrences(of: "\r", with: "\n")
        
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var isInsideQuotes = false
        
        for character in normalizedText {
            if isInsideQuotes {
                if character == "\"" {
                    isInsideQuotes = false
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    isInsideQuotes = true
                case ",":
                    row.append(field)
                    field = ""
                case "\n":
                    row.append(field)
                    if !row.allSatisfy(\.isEmpty) {
                        rows.append(row)
                    }
                    row = []
                    field = ""
                default:
                    field.append(character)
                }
            }
        }

        // Don't forget the last field/row if file doesn't end with newline
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            if !row.allSatisfy(\.isEmpty) {
                rows.append(row)
            }
        }

        return rows
    }
}

enum CSVImportError: LocalizedError {
    case invalidHeader(found: [String], expected: [String])

    var errorDescription: String? {
        switch self {
        case .invalidHeader(let found, let expected):
            return """
            The CSV headers are invalid.
            
            Found: \(found.joined(separator: ", "))
            Expected: \(expected.joined(separator: ", "))
            
            Export a fresh file from the app and edit that file.
            """
        }
    }
}
