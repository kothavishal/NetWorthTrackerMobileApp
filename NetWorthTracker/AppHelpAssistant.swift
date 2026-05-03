import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    let content: String

    init(id: UUID = UUID(), role: Role, content: String) {
        self.id = id
        self.role = role
        self.content = content
    }
}

struct HelpTopic: Identifiable {
    let id = UUID()
    let title: String
    let keywords: [String]
    let aliases: [String]
    let answer: String
    let suggestions: [String]
}

struct HelpResponse {
    let message: String
    let suggestions: [String]
}

enum AppHelpRepository {
    static let starterPrompts: [String] = [
        "What can I do in this app?",
        "How does the Equity tab work?",
        "How do I link a property to a liability?",
        "How do owner filters and joint accounts work?",
        "What does principal mean?"
    ]

    static let topics: [HelpTopic] = [
        HelpTopic(
            title: "Overview",
            keywords: ["what can i do", "features", "overview", "tabs", "use this app", "what else", "help"],
            aliases: ["app", "feature", "screen", "tab"],
            answer: "This app tracks net worth, account balances, equity, and income history. Use Dashboard for net worth summaries and trends, Insights for category and owner breakdowns, Equity to chart assets linked to liabilities, and Income to track W-2s, tax returns, and other income.",
            suggestions: [
                "How does the Dashboard work?",
                "How does the Equity tab work?",
                "How do I import or export data?"
            ]
        ),
        HelpTopic(
            title: "Dashboard",
            keywords: ["dashboard", "net worth", "assets", "liabilities", "filters", "summary", "chart"],
            aliases: ["asset", "liability", "filter", "history", "trend"],
            answer: "Dashboard shows your total net worth, total assets, total liabilities, and historical net worth chart. You can filter by owner and category, and the totals update to reflect the active filters.",
            suggestions: [
                "How do owner filters and joint accounts work?",
                "How do categories affect net worth?",
                "How do I add or edit an account?"
            ]
        ),
        HelpTopic(
            title: "Equity",
            keywords: ["equity", "property", "liability", "mortgage", "loan", "linked", "house", "vehicle"],
            aliases: ["linked account", "equity graph", "linked liability", "asset equity"],
            answer: "The Equity tab charts asset value minus linked liabilities over time. To make an equity graph, edit or create an asset account like Property, Real Estate, or Vehicle, then link one or more liabilities such as a mortgage or loan in the Linked Liabilities section.",
            suggestions: [
                "How do I link a property to a liability?",
                "Why is my equity graph empty?",
                "What account types can link liabilities?"
            ]
        ),
        HelpTopic(
            title: "Link Liability",
            keywords: ["link property", "link liability", "linked liabilities", "mortgage", "equity graph empty", "connect loan"],
            aliases: ["tie property", "attach mortgage", "connect liability"],
            answer: "Open the asset account form, choose an asset type that supports equity tracking, and use the Linked Liabilities section to select mortgages or loans. Once an asset has linked liabilities and both sides have balance history, the Equity tab can chart the equity trend.",
            suggestions: [
                "What account types can link liabilities?",
                "How do I add balance history?",
                "How does the Equity tab work?"
            ]
        ),
        HelpTopic(
            title: "Owners",
            keywords: ["owner", "joint", "split", "household", "person", "filters", "shared account"],
            aliases: ["owners", "joint account", "owner filter", "shared"],
            answer: "Accounts can have one owner or multiple owners. Joint accounts use comma-separated owners and are split evenly when you filter by a single owner. The Dashboard and Insights views can switch between household-level and owner-level views.",
            suggestions: [
                "How do I add a joint account?",
                "How do owner filters affect net worth?",
                "What can I do in Insights?"
            ]
        ),
        HelpTopic(
            title: "Insights",
            keywords: ["insights", "allocation", "owner breakdown", "category breakdown", "pie chart", "trends", "categories", "category"],
            aliases: ["breakdown", "allocation chart", "insight", "chart categories"],
            answer: "Insights lets you analyze accounts by category or by owner. You can switch between assets and liabilities, filter categories or owners, and review allocation and trend charts for the selected slice.",
            suggestions: [
                "How do owner filters and joint accounts work?",
                "How does the Dashboard work?",
                "How does the Equity tab work?"
            ]
        ),
        HelpTopic(
            title: "Income",
            keywords: ["income", "w2", "tax return", "tax", "other income", "payroll", "deductions"],
            aliases: ["w-2", "income tab", "taxes", "yearly income"],
            answer: "Income tracks W-2 records, tax returns, and other income by year. The app can summarize gross income, taxes, deductions, estimated spending, and net worth growth across years, with optional owner filtering for personal views.",
            suggestions: [
                "How do I add a W-2 or tax return?",
                "What does Income calculate?",
                "How do owner filters affect income?"
            ]
        ),
        HelpTopic(
            title: "Import Export",
            keywords: ["import", "export", "csv", "backup", "transfer", "share data"],
            aliases: ["download csv", "upload csv", "move data", "backup data"],
            answer: "You can import and export app data as CSV. The transfer flow includes account snapshots and can also include W-2, tax return, and other income records so you can back up or move your data.",
            suggestions: [
                "What can I do in this app?",
                "How do I add balance history?",
                "How does Income work?"
            ]
        ),
        HelpTopic(
            title: "Accounts",
            keywords: ["add account", "edit account", "balance history", "snapshot", "principal", "category"],
            aliases: ["account", "account type", "snapshot history", "account form"],
            answer: "Create accounts with a name, owner, category, balance, principal, and date. Editing an account lets you add new balance snapshots over time, which powers historical net worth and equity charts.",
            suggestions: [
                "How do I add a joint account?",
                "How do I link a property to a liability?",
                "Why is my equity graph empty?"
            ]
        ),
        HelpTopic(
            title: "Categories",
            keywords: ["categories", "category", "what does categories mean", "account categories", "types of accounts", "what are categories"],
            aliases: ["account type", "account types", "asset category", "liability category"],
            answer: "Categories are the account types used throughout the app. They label each account as something like Cash, Stocks, Property, Real Estate, Vehicle, Crypto, HSA, 401k, 529, Credit Card, Loan, Mortgage, or Other Liability. Categories drive how accounts are grouped in Insights, how filters work on Dashboard, and whether an account is treated as an asset or liability.",
            suggestions: [
                "What account types can link liabilities?",
                "How do categories affect net worth?",
                "How does Insights use categories?"
            ]
        ),
        HelpTopic(
            title: "Principal",
            keywords: ["principal", "cost basis", "what does principal mean", "total principal", "principal vs balance"],
            aliases: ["original amount", "starting amount", "invested amount"],
            answer: "Principal is the base amount you entered for an account, such as the original amount invested, borrowed, or paid in. Balance is the current value from the latest snapshot. The app can compare an account's current balance against principal to show growth, loss, or payoff progress.",
            suggestions: [
                "What is a snapshot?",
                "How does the Dashboard work?",
                "How does comparison to principal work?"
            ]
        ),
        HelpTopic(
            title: "Snapshots",
            keywords: ["snapshot", "snapshots", "balance history", "history entry", "what is a snapshot"],
            aliases: ["historical balance", "balance point", "history"],
            answer: "A snapshot is a dated balance entry for an account. Snapshots build the account's history over time, and the app uses them to draw net worth charts, account trends, and equity graphs.",
            suggestions: [
                "How do I add balance history?",
                "How does the Equity tab work?",
                "What does principal mean?"
            ]
        ),
        HelpTopic(
            title: "Owner Share",
            keywords: ["owner share", "split ownership", "joint account split", "how is owner share calculated"],
            aliases: ["equal split", "shared ownership", "owner portion"],
            answer: "Owner share is the portion of a joint account assigned to one owner when you filter by person. In this app, joint accounts are split evenly across the listed owners, so two owners means each person sees half of that account in owner-filtered views.",
            suggestions: [
                "How do owner filters and joint accounts work?",
                "What does household mean?",
                "How do categories affect net worth?"
            ]
        ),
        HelpTopic(
            title: "Deductions",
            keywords: ["deductions", "what are deductions", "pre tax deductions", "tax deductions"],
            aliases: ["pretax deductions", "standard deduction", "itemized deduction"],
            answer: "Deductions reduce taxable income in the Income area of the app. W-2 records track pre-tax deductions like 401k, HSA, and other payroll deductions, while tax returns can also store standard or itemized deductions taken for that year.",
            suggestions: [
                "What does Income calculate?",
                "What is total compensation?",
                "What does filing status mean?"
            ]
        ),
        HelpTopic(
            title: "Total Compensation",
            keywords: ["total compensation", "total comp", "what is total comp", "compensation"],
            aliases: ["gross plus deductions", "income plus pretax"],
            answer: "Total compensation is broader than take-home pay. In the app it includes gross income plus pre-tax contributions and deductions, such as 401k, HSA, and other pre-tax amounts, so you can compare earnings before taxes and saving elections reduce cash flow.",
            suggestions: [
                "What does Income calculate?",
                "What are deductions?",
                "What does effective tax rate mean?"
            ]
        ),
        HelpTopic(
            title: "Filing Status",
            keywords: ["filing status", "what does filing status mean", "tax status", "married filing jointly"],
            aliases: ["single", "joint", "separate", "head of household"],
            answer: "Filing status is the tax return status for a year, such as Single, Married Filing Jointly, Married Filing Separately, or Head of Household. The app stores it with tax return records so yearly income and tax summaries reflect the household tax context.",
            suggestions: [
                "What does Income calculate?",
                "What are deductions?",
                "What does effective tax rate mean?"
            ]
        ),
        HelpTopic(
            title: "Refunds",
            keywords: ["refund", "refunds", "owed", "tax refund", "federal refund", "state refund"],
            aliases: ["amount owed", "tax owed", "refund or owed"],
            answer: "Refunds in the Income area represent money returned after filing taxes, while negative values can represent money still owed. The app uses refunds and owed amounts to estimate actual taxes paid instead of just raw withholding numbers.",
            suggestions: [
                "What does effective tax rate mean?",
                "What does Income calculate?",
                "What are deductions?"
            ]
        ),
        HelpTopic(
            title: "Effective Tax Rate",
            keywords: ["effective tax rate", "tax rate", "what is effective tax rate"],
            aliases: ["actual tax rate", "overall tax rate"],
            answer: "Effective tax rate is total tax paid divided by gross income for a year. In the app, it uses the tax return totals after refunds or amounts owed, giving you a practical view of how much of gross income went to taxes.",
            suggestions: [
                "What does Income calculate?",
                "What are deductions?",
                "What does filing status mean?"
            ]
        )
    ]
}

struct AppHelpAssistant {
    func respond(to query: String) -> HelpResponse {
        let normalizedQuery = normalize(query)
        guard !normalizedQuery.isEmpty else {
            return HelpResponse(
                message: "Ask about a feature like Dashboard, Equity, Income, owners, or CSV import and export.",
                suggestions: AppHelpRepository.starterPrompts
            )
        }

        let rankedTopics = rankedTopics(for: normalizedQuery)

        guard let best = rankedTopics.first, best.score > 0 else {
            return HelpResponse(
                message: "I can help with app features, but I only use built-in help right now. Try asking about Dashboard, Equity linking, owner filters, Income tracking, or CSV import and export.",
                suggestions: AppHelpRepository.starterPrompts
            )
        }

        let secondaryTopics = rankedTopics
            .dropFirst()
            .filter { $0.score > 0 }
            .prefix(2)
            .map(\.topic.title)

        let followUpLine: String
        if secondaryTopics.isEmpty {
            followUpLine = ""
        } else {
            followUpLine = "\n\nRelated areas: \(secondaryTopics.joined(separator: ", "))."
        }

        return HelpResponse(
            message: best.topic.answer + followUpLine,
            suggestions: best.topic.suggestions
        )
    }

    func relevantTopics(for query: String, limit: Int = 3) -> [HelpTopic] {
        let normalizedQuery = normalize(query)
        guard !normalizedQuery.isEmpty else { return [] }

        return rankedTopics(for: normalizedQuery)
            .filter { $0.score > 0 }
            .prefix(limit)
            .map(\.topic)
    }

    private func rankedTopics(for normalizedQuery: String) -> [(topic: HelpTopic, score: Int)] {
        AppHelpRepository.topics
            .map { topic in
                (topic: topic, score: score(topic: topic, against: normalizedQuery))
            }
            .sorted { lhs, rhs in
                if lhs.score == rhs.score {
                    return lhs.topic.title < rhs.topic.title
                }
                return lhs.score > rhs.score
            }
    }

    private func score(topic: HelpTopic, against query: String) -> Int {
        let normalizedTopicWords = Set(topic.keywords.flatMap(tokenize))
            .union(topic.aliases.flatMap(tokenize))
            .union(tokenize(topic.title))

        let normalizedQueryWords = tokenize(query)

        let phraseScore = (topic.keywords + topic.aliases).reduce(0) { partialResult, keyword in
            let normalizedKeyword = normalize(keyword)
            guard !normalizedKeyword.isEmpty else { return partialResult }
            if query == normalizedKeyword {
                return partialResult + 8
            }
            if query.contains(normalizedKeyword) {
                return partialResult + 5
            }
            return partialResult
        }

        let sharedWordScore = normalizedQueryWords.reduce(0) { partialResult, word in
            normalizedTopicWords.contains(word) ? partialResult + 2 : partialResult
        }

        return phraseScore + sharedWordScore
    }

    private func normalize(_ text: String) -> String {
        text
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func tokenize(_ text: String) -> [String] {
        normalize(text)
            .split(separator: " ")
            .map { normalizeToken(String($0)) }
            .filter { !$0.isEmpty }
    }

    private func normalizeToken(_ token: String) -> String {
        var value = token
        if value.hasSuffix("ies"), value.count > 3 {
            value = String(value.dropLast(3)) + "y"
        } else if value.hasSuffix("s"), value.count > 3, !value.hasSuffix("ss") {
            value = String(value.dropLast())
        }
        return value
    }
}
