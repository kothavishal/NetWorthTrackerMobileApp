import SwiftUI
import SwiftData

struct AccountFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    var account: Account? // nil = adding new

    @State private var name: String = ""
    @State private var balanceText: String = ""
    @State private var principalText: String = ""
    @State private var category: AccountCategory = .cash
    @State private var selectedDate: Date = Date()

    private var isEditing: Bool { account != nil }
    private var isCreating: Bool { account == nil }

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

                    HStack {
                        Text("$")
                        TextField("Balance", text: $balanceText)
                    }

                    HStack {
                        Text("$")
                        TextField("Total principal", text: $principalText, prompt: Text("Total principal"))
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
                    balanceText = String(account.balance)
                    principalText = account.principal == 0 ? "" : String(account.principal)
                    category = account.category
                    selectedDate = account.sortedSnapshots.last?.date ?? Date()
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
            account.category = category
            account.principal = principal

            if shouldAddSnapshot(balance: balance, date: selectedDate, account: account) {
                account.addSnapshot(balance: balance, date: selectedDate)
            }
        } else {
            let newAccount = Account(
                name: name,
                balance: balance,
                category: category,
                principal: principal,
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
