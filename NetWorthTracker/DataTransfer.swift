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
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = Data(text.utf8)
        return .init(regularFileWithContents: data)
    }
}

enum AccountsCSVCodec {
    static let headers = [
        "account_name",
        "category",
        "principal",
        "snapshot_date",
        "balance"
    ]

    static func export(accounts: [Account]) -> String {
        var rows = [headers.joined(separator: ",")]
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]

        for account in accounts.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            for snapshot in account.sortedSnapshots {
                rows.append([
                    account.name,
                    account.category.rawValue,
                    String(account.principal),
                    formatter.string(from: snapshot.date),
                    String(snapshot.balance)
                ].map(escape).joined(separator: ","))
            }
        }

        return rows.joined(separator: "\n")
    }

    static func exportFileURL(accounts: [Account]) throws -> URL {
        let csvText = export(accounts: accounts)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("NetWorthTracker-Export")
            .appendingPathExtension("csv")

        try csvText.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    static func `import`(csvText: String, into modelContext: ModelContext) throws -> Int {
        let rows = parse(csvText)
        guard !rows.isEmpty else { return 0 }
        guard rows[0].map(normalizeHeader) == headers else {
            throw CSVImportError.invalidHeader
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        var existingAccounts = try modelContext.fetch(FetchDescriptor<Account>())
        var importedCount = 0

        for row in rows.dropFirst() where row.count >= headers.count {
            let name = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let categoryRaw = row[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let principalText = row[2].trimmingCharacters(in: .whitespacesAndNewlines)
            let dateText = row[3].trimmingCharacters(in: .whitespacesAndNewlines)
            let balanceText = row[4].trimmingCharacters(in: .whitespacesAndNewlines)

            guard !name.isEmpty,
                  let category = AccountCategory(rawValue: categoryRaw),
                  let principal = Double(principalText),
                  let date = formatter.date(from: dateText),
                  let balance = Double(balanceText) else {
                continue
            }

            let account = existingAccounts.first(where: {
                $0.name == name && $0.category == category
            }) ?? {
                let newAccount = Account(name: name, balance: balance, category: category, principal: principal, date: date)
                modelContext.insert(newAccount)
                existingAccounts.append(newAccount)
                return newAccount
            }()

            account.name = name
            account.category = category
            account.principal = principal

            if let existingSnapshot = account.sortedSnapshots.first(where: {
                Calendar.current.isDate($0.date, inSameDayAs: date)
            }) {
                existingSnapshot.balance = balance
                existingSnapshot.date = date
            } else {
                account.addSnapshot(balance: balance, date: date)
            }

            importedCount += 1
        }

        try modelContext.save()
        return importedCount
    }

    private nonisolated static func escape(_ field: String) -> String {
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    private nonisolated static func normalizeHeader(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private nonisolated static func parse(_ csvText: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var isInsideQuotes = false
        let characters = Array(csvText)
        var index = 0

        while index < characters.count {
            let character = characters[index]

            if isInsideQuotes {
                if character == "\"" {
                    let nextIndex = index + 1
                    if nextIndex < characters.count && characters[nextIndex] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        isInsideQuotes = false
                    }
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
                case "\r":
                    break
                default:
                    field.append(character)
                }
            }

            index += 1
        }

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
    case invalidHeader

    var errorDescription: String? {
        switch self {
        case .invalidHeader:
            return "The CSV headers are invalid. Export a fresh file from the app and edit that file."
        }
    }
}
