import SwiftUI
import SwiftData

struct AccountFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query private var allAccounts: [Account]

    var account: Account? // nil = adding new
    var defaultDate: Date? // passed from parent for new accounts

    @State private var name: String = ""
    @State private var selectedOwners: Set<String> = []
    @State private var newOwnerText: String = ""
    @State private var balanceText: String = ""
    @State private var principalText: String = ""
    @State private var category: AccountCategory = .cash
    @State private var selectedDate: Date
    @State private var linkedLiabilityIds: Set<UUID> = []

    init(account: Account? = nil, defaultDate: Date? = nil) {
        self.account = account
        self.defaultDate = defaultDate
        // Initialize selectedDate: from existing account, from defaultDate, or today
        if let account = account {
            self._selectedDate = State(initialValue: account.sortedSnapshots.last?.date ?? Date())
        } else {
            self._selectedDate = State(initialValue: defaultDate ?? Date())
        }
    }

    private var isEditing: Bool { account != nil }

    private var liabilityAccounts: [Account] {
        allAccounts.filter { !$0.category.isAsset && $0.id != account?.id }
    }
    private var isCreating: Bool { account == nil }

    /// All known owner names from existing accounts
    private var knownOwners: [String] {
        Array(Set(allAccounts.flatMap { $0.owners })).sorted()
    }

    /// Combined owner string for saving
    private var ownerString: String {
        selectedOwners.sorted().joined(separator: ", ")
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty &&
        Double(balanceText) != nil &&
        Double(principalText) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account Details") {
                    TextField("Account name", text: $name)

                    // Owner selection
                    Menu {
                        ForEach(knownOwners, id: \.self) { ownerName in
                            Button {
                                if selectedOwners.contains(ownerName) {
                                    selectedOwners.remove(ownerName)
                                } else {
                                    selectedOwners.insert(ownerName)
                                }
                            } label: {
                                HStack {
                                    Text(ownerName)
                                    if selectedOwners.contains(ownerName) {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Text("Owners")
                            Spacer()
                            Text(selectedOwners.isEmpty ? "Select" : selectedOwners.sorted().joined(separator: ", "))
                                .foregroundStyle(selectedOwners.isEmpty ? .secondary : .primary)
                        }
                    }
                    HStack {
                        TextField("Add new owner", text: $newOwnerText)
                        if !newOwnerText.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button {
                                let trimmed = newOwnerText.trimmingCharacters(in: .whitespaces)
                                selectedOwners.insert(trimmed)
                                newOwnerText = ""
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.indigo)
                            }
                        }
                    }
                    if selectedOwners.count > 1 {
                        Text("Joint account: \(selectedOwners.sorted().joined(separator: " & "))")
                            .font(.caption)
                            .foregroundStyle(.indigo)
                    }

                    HStack {
                        Text("$")
                        TextField("Balance", text: $balanceText)
                    }

                    HStack {
                        Text("$")
                        TextField(category.principalLabel, text: $principalText, prompt: Text(category.principalLabel))
                    }

                    DatePicker("Date", selection: $selectedDate, displayedComponents: .date)
                }

                Section("Category") {
                    Picker("Type", selection: $category) {
                        ForEach(AccountCategory.allCases, id: \.self) { cat in
                            Text("\(cat.emoji) \(cat.rawValue)").tag(cat)
                        }
                    }
                    .pickerStyle(.menu)
                }

                // Link liability for equity tracking (only for assets)
                if category.canLinkLiability && !liabilityAccounts.isEmpty {
                    Section("Linked Liabilities") {
                        Menu {
                            ForEach(liabilityAccounts) { liability in
                                Button {
                                    if linkedLiabilityIds.contains(liability.id) {
                                        linkedLiabilityIds.remove(liability.id)
                                    } else {
                                        linkedLiabilityIds.insert(liability.id)
                                    }
                                } label: {
                                    HStack {
                                        Text("\(liability.category.emoji) \(liability.name)")
                                        if linkedLiabilityIds.contains(liability.id) {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                Text("Liabilities")
                                Spacer()
                                let selected = liabilityAccounts.filter { linkedLiabilityIds.contains($0.id) }
                                if selected.isEmpty {
                                    Text("None")
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(selected.map(\.name).joined(separator: ", "))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Text("Link mortgages or loans to track equity")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                // Show history when editing
                if let account, !account.sortedSnapshots.isEmpty {
                    Section("Balance History") {
                        ForEach(account.sortedSnapshots.reversed(), id: \.id) { snapshot in
                            HStack {
                                Text(snapshot.date.formatted(date: .abbreviated, time: .omitted))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(snapshot.balance.formatted(.currency(code: "USD")))
                                    .fontWeight(.medium)
                            }
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Account" : "New Account")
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
                if let account {
                    name = account.name
                    selectedOwners = Set(account.owners)
                    balanceText = String(account.balance)
                    principalText = account.principal == 0 ? "" : String(account.principal)
                    category = account.category
                    linkedLiabilityIds = Set(account.linkedLiabilityIdList)
                } else {
                    principalText = ""
                }
            }
            .onChange(of: balanceText) { _, newValue in
                guard isCreating,
                      let balance = Double(newValue),
                      principalText.isEmpty else { return }
                principalText = String(balance)
            }
        }
    }

    private func save() {
        guard let balance = Double(balanceText),
              let principal = Double(principalText) else { return }
        if let account {
            account.name = name
            account.owner = ownerString
            account.category = category
            account.principal = principal
            account.linkedLiability = linkedLiabilityIds.first.flatMap { id in allAccounts.first(where: { $0.id == id }) }
            account.setLinkedLiabilities(Array(linkedLiabilityIds))

            if shouldAddSnapshot(balance: balance, date: selectedDate, account: account) {
                account.addSnapshot(balance: balance, date: selectedDate)
            }
        } else {
            let newAccount = Account(
                name: name,
                balance: balance,
                category: category,
                principal: principal,
                owner: ownerString,
                date: selectedDate
            )
            modelContext.insert(newAccount)
        }

        try? modelContext.save()
    }

    private func shouldAddSnapshot(balance: Double, date: Date, account: Account) -> Bool {
        guard let latestSnapshot = account.sortedSnapshots.last else { return true }

        let sameDay = Calendar.current.isDate(latestSnapshot.date, inSameDayAs: date)
        return latestSnapshot.balance != balance || !sameDay
    }
}
