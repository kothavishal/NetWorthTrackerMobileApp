import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

struct AppChatContext {
    let accounts: [Account]
    let w2Records: [W2Record]
    let taxReturns: [TaxReturn]
    let otherIncomes: [OtherIncome]
}

struct AppChatReply {
    let response: HelpResponse
    let usedFoundationModel: Bool
}

@MainActor
final class AppChatService {
    private let assistant = AppHelpAssistant()
    private let foundationInstructions = """
    You are the in-app assistant for Net Worth Tracker.
    Answer only from the supplied app knowledge.
    Use supplied setup diagnostics when they are present.
    Do not claim to inspect balances, account names, or raw financial records.
    If the supplied knowledge is insufficient, say so briefly and point to the closest relevant feature.
    Keep answers concise, direct, and product-specific.
    """

    #if canImport(FoundationModels)
    private var foundationSessionStorage: Any?
    #endif

    func reply(to question: String, context: AppChatContext) async -> AppChatReply {
        let fallback = assistant.respond(to: question)
        let topics = assistant.relevantTopics(for: question)
        let reasoning = reasoningSnapshot(for: question, context: context)

        if let reasoning {
            let localReasonedResponse = HelpResponse(
                message: reasoning.localAnswer,
                suggestions: reasoning.suggestions.isEmpty ? fallback.suggestions : reasoning.suggestions
            )

            #if canImport(FoundationModels)
            if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
                do {
                    let responseText = try await generateResponse(
                        for: question,
                        topics: topics,
                        reasoning: reasoning
                    )
                    let trimmed = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        return AppChatReply(
                            response: HelpResponse(message: trimmed, suggestions: localReasonedResponse.suggestions),
                            usedFoundationModel: true
                        )
                    }
                } catch {
                    return AppChatReply(response: localReasonedResponse, usedFoundationModel: false)
                }
            }
            #endif

            return AppChatReply(response: localReasonedResponse, usedFoundationModel: false)
        }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable, !topics.isEmpty {
            do {
                let responseText = try await generateResponse(for: question, topics: topics, reasoning: nil)
                let trimmed = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return AppChatReply(
                        response: HelpResponse(message: trimmed, suggestions: fallback.suggestions),
                        usedFoundationModel: true
                    )
                }
            } catch {
                return AppChatReply(response: fallback, usedFoundationModel: false)
            }
        }
        #endif

        return AppChatReply(response: fallback, usedFoundationModel: false)
    }

    func resetConversation() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            foundationSessionStorage = nil
        }
        #endif
    }

    func statusMessage() -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return "Apple Intelligence answers from app help plus derived setup diagnostics. No balances, account names, or raw records are sent as chat context."
            case .unavailable(.deviceNotEligible):
                return "This assistant uses local app help and setup diagnostics on this device. No balances, account names, or raw records are sent as chat context."
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Apple Intelligence is off, so this assistant is using local app help and setup diagnostics only. No balances, account names, or raw records are sent as chat context."
            case .unavailable(.modelNotReady):
                return "The on-device model is still getting ready, so this assistant is using local app help and setup diagnostics only. No balances, account names, or raw records are sent as chat context."
            case .unavailable:
                return "This assistant is using local app help and setup diagnostics only. No balances, account names, or raw records are sent as chat context."
            }
        }
        #endif

        return "This assistant is using local app help and setup diagnostics only. No balances, account names, or raw records are sent as chat context."
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func generateResponse(
        for question: String,
        topics: [HelpTopic],
        reasoning: AppReasoningSnapshot?
    ) async throws -> String {
        let knowledge = topics.map { topic in
            "\(topic.title): \(topic.answer)"
        }.joined(separator: "\n")
        let diagnosticFacts = reasoning?.facts.joined(separator: "\n") ?? "None"

        let session = foundationSession()
        guard !session.isResponding else {
            throw AppChatServiceError.sessionBusy
        }

        let prompt = """
        App knowledge:
        \(knowledge)

        Derived setup diagnostics:
        \(diagnosticFacts)

        User question:
        \(question)

        Write a helpful answer about this app.
        Use the diagnostics if they help answer the question.
        Preserve useful context from earlier turns when the user asks a follow-up.
        Do not mention model limitations unless the supplied knowledge truly does not cover the question.
        """

        let response = try await session.respond(to: prompt)
        return response.content
    }

    @available(iOS 26.0, *)
    private func foundationSession() -> LanguageModelSession {
        if let session = foundationSessionStorage as? LanguageModelSession {
            return session
        }

        let newSession = LanguageModelSession(model: .default, instructions: foundationInstructions)
        foundationSessionStorage = newSession
        return newSession
    }
    #endif

    private func reasoningSnapshot(for question: String, context: AppChatContext) -> AppReasoningSnapshot? {
        let normalized = normalize(question)
        if matchesAny(normalized, keywords: ["equity", "linked", "liability", "mortgage", "loan", "property"]) {
            return equitySnapshot(context: context)
        }
        if matchesAny(normalized, keywords: ["owner", "joint", "household", "split", "shared"]) {
            return ownerSnapshot(context: context)
        }
        if matchesAny(normalized, keywords: ["income", "w2", "tax", "deduction", "refund", "filing status", "payroll"]) {
            return incomeSnapshot(context: context)
        }
        return nil
    }

    private func equitySnapshot(context: AppChatContext) -> AppReasoningSnapshot {
        let assetAccounts = context.accounts.filter { $0.category.isAsset }
        let equityEligibleAssets = assetAccounts.filter { $0.category.canLinkLiability }
        let liabilityAccounts = context.accounts.filter { !$0.category.isAsset }
        let linkedAssets = equityEligibleAssets.filter { !$0.linkedLiabilityIdList.isEmpty }
        let assetsMissingLinks = equityEligibleAssets.count - linkedAssets.count
        let assetsWithHistory = equityEligibleAssets.filter { $0.snapshots.count >= 2 }.count
        let liabilitiesWithHistory = liabilityAccounts.filter { $0.snapshots.count >= 2 }.count

        let facts = [
            "Equity-eligible asset accounts: \(equityEligibleAssets.count)",
            "Linked asset accounts: \(linkedAssets.count)",
            "Eligible assets missing linked liabilities: \(max(0, assetsMissingLinks))",
            "Liability accounts available to link: \(liabilityAccounts.count)",
            "Equity-eligible assets with at least two balance snapshots: \(assetsWithHistory)",
            "Liability accounts with at least two balance snapshots: \(liabilitiesWithHistory)"
        ]

        let localAnswer: String
        if equityEligibleAssets.isEmpty {
            localAnswer = "You do not have any equity-eligible asset accounts yet. Add an asset like Property, Real Estate, Vehicle, or 401k, then link liabilities in the account form to use the Equity tab."
        } else if linkedAssets.isEmpty {
            localAnswer = "You have \(equityEligibleAssets.count) equity-eligible asset account\(equityEligibleAssets.count == 1 ? "" : "s"), but none are linked to liabilities yet. Edit the asset account and use Linked Liabilities to connect a mortgage or loan before the Equity tab can chart equity."
        } else if assetsWithHistory == 0 || liabilitiesWithHistory == 0 {
            localAnswer = "Your equity setup is partially in place, but the chart may stay limited because the linked accounts need balance history. Add dated balance snapshots to both the asset and liability sides so the Equity tab has enough history to chart."
        } else {
            localAnswer = "Your equity setup looks active: \(linkedAssets.count) asset account\(linkedAssets.count == 1 ? "" : "s") already have linked liabilities. If a chart still looks empty, check that both the asset and liability have snapshot history on the dates you expect."
        }

        return AppReasoningSnapshot(
            localAnswer: localAnswer,
            facts: facts,
            suggestions: [
                "How do I link a property to a liability?",
                "What account types can link liabilities?",
                "How do I add balance history?"
            ]
        )
    }

    private func ownerSnapshot(context: AppChatContext) -> AppReasoningSnapshot {
        let ownerNames = Set(context.accounts.flatMap(\.owners))
        let jointAccounts = context.accounts.filter { $0.isJoint }
        let accountsWithoutOwners = context.accounts.filter { $0.owners.isEmpty }.count

        let facts = [
            "Distinct owners found in accounts: \(ownerNames.count)",
            "Joint accounts: \(jointAccounts.count)",
            "Accounts missing owner names: \(accountsWithoutOwners)",
            "Owner filters split joint accounts evenly across listed owners"
        ]

        let localAnswer: String
        if ownerNames.isEmpty {
            localAnswer = "No owner names are set on your accounts yet, so owner filters and owner-based insights will stay empty. Add owners in the account form to enable household and per-person views."
        } else if jointAccounts.isEmpty {
            localAnswer = "Owner filters are available because you have \(ownerNames.count) owner name\(ownerNames.count == 1 ? "" : "s") on your accounts. Right now there are no joint accounts, so filtered totals will use each account's full value."
        } else {
            localAnswer = "Owner filters are active and you have \(jointAccounts.count) joint account\(jointAccounts.count == 1 ? "" : "s"). When filtering to a single owner, the app splits each joint account evenly across the listed owners."
        }

        return AppReasoningSnapshot(
            localAnswer: localAnswer,
            facts: facts,
            suggestions: [
                "How do owner filters and joint accounts work?",
                "How do I add a joint account?",
                "What does owner share mean?"
            ]
        )
    }

    private func incomeSnapshot(context: AppChatContext) -> AppReasoningSnapshot {
        let years = Set(context.w2Records.map(\.year))
            .union(context.taxReturns.map(\.year))
            .union(context.otherIncomes.map(\.year))
            .sorted()
        let ownerCount = Set(context.w2Records.map(\.owner)).count
        let taxReturnYears = Set(context.taxReturns.map(\.year))
        let w2Years = Set(context.w2Records.map(\.year))
        let missingTaxReturnYears = w2Years.subtracting(taxReturnYears).sorted()

        let facts = [
            "W-2 records: \(context.w2Records.count)",
            "Tax return records: \(context.taxReturns.count)",
            "Other income records: \(context.otherIncomes.count)",
            "Years with income-related data: \(years.map(String.init).joined(separator: ", ").ifEmpty("none"))",
            "Distinct W-2 owners: \(ownerCount)",
            "Years with W-2 data but no tax return: \(missingTaxReturnYears.map(String.init).joined(separator: ", ").ifEmpty("none"))"
        ]

        let localAnswer: String
        if years.isEmpty {
            localAnswer = "There is no income data yet. Add W-2 records, tax returns, or other income entries in the Income tab to unlock yearly summaries and tax insights."
        } else if context.taxReturns.isEmpty && !context.w2Records.isEmpty {
            localAnswer = "Income tracking is partially set up. You already have W-2 data, but no tax returns yet, so some household-level income and tax summaries will fall back to W-2 totals only."
        } else if !missingTaxReturnYears.isEmpty {
            localAnswer = "Income tracking is active across \(years.count) year\(years.count == 1 ? "" : "s"). Some years have W-2 data without a tax return, so those years may show less complete tax and deduction context."
        } else {
            localAnswer = "Income tracking looks well populated across \(years.count) year\(years.count == 1 ? "" : "s"). You have W-2, tax return, and optional other income coverage available for richer yearly summaries."
        }

        return AppReasoningSnapshot(
            localAnswer: localAnswer,
            facts: facts,
            suggestions: [
                "What does Income calculate?",
                "How do I add a W-2 or tax return?",
                "What does effective tax rate mean?"
            ]
        )
    }

    private func matchesAny(_ text: String, keywords: [String]) -> Bool {
        keywords.contains { text.contains(normalize($0)) }
    }

    private func normalize(_ text: String) -> String {
        text
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct AppReasoningSnapshot {
    let localAnswer: String
    let facts: [String]
    let suggestions: [String]
}

private enum AppChatServiceError: Error {
    case sessionBusy
}

private extension String {
    func ifEmpty(_ fallback: String) -> String {
        isEmpty ? fallback : self
    }
}
