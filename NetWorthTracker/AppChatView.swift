import SwiftUI
import Combine
import SwiftData

@MainActor
final class AppChatViewModel: ObservableObject {
    @Published var draft = ""
    @Published private(set) var messages: [ChatMessage]
    @Published private(set) var suggestions: [String]
    @Published private(set) var footerMessage = ""
    @Published private(set) var isResponding = false

    private let service = AppChatService()

    init() {
        let welcome = ChatMessage(
            role: .assistant,
            content: "Ask about features in Net Worth Tracker. I can answer from built-in app help, and when Apple Intelligence is available I use it to understand the question more naturally without sending account data."
        )
        self.messages = [welcome]
        self.suggestions = AppHelpRepository.starterPrompts
        Task {
            footerMessage = await service.statusMessage()
        }
    }

    func sendDraft(context: AppChatContext) {
        let trimmedDraft = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDraft.isEmpty, !isResponding else { return }
        draft = ""
        send(trimmedDraft, context: context)
    }

    func sendSuggestion(_ suggestion: String, context: AppChatContext) {
        guard !isResponding else { return }
        send(suggestion, context: context)
    }

    private func send(_ text: String, context: AppChatContext) {
        messages.append(ChatMessage(role: .user, content: text))
        isResponding = true

        Task {
            let reply = await service.reply(to: text, context: context)
            messages.append(ChatMessage(role: .assistant, content: reply.response.message))
            suggestions = reply.response.suggestions
            footerMessage = await service.statusMessage()
            isResponding = false
        }
    }
}

struct AppChatView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]
    @Query(sort: \W2Record.year) private var w2Records: [W2Record]
    @Query(sort: \TaxReturn.year) private var taxReturns: [TaxReturn]
    @Query private var otherIncomes: [OtherIncome]
    @StateObject private var viewModel = AppChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(viewModel.messages) { message in
                                ChatBubble(message: message)
                                    .id(message.id)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 20)
                    }
                    .background(Color(.systemGroupedBackground))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        isInputFocused = false
                    }
                    .onAppear {
                        scrollToLatest(with: proxy)
                    }
                    .onChange(of: viewModel.messages) { _, _ in
                        scrollToLatest(with: proxy)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    if viewModel.isResponding {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Generating answer...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !viewModel.suggestions.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(viewModel.suggestions, id: \.self) { suggestion in
                                    Button {
                                        isInputFocused = false
                                        viewModel.sendSuggestion(suggestion, context: chatContext)
                                    } label: {
                                        Text(suggestion)
                                            .font(.caption.weight(.medium))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 10)
                                            .background(Color.indigo.opacity(0.12))
                                            .foregroundStyle(Color.indigo)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(viewModel.isResponding)
                                }
                            }
                        }
                    }

                    HStack(alignment: .bottom, spacing: 12) {
                        TextField("Ask about a feature", text: $viewModel.draft, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(1...4)
                            .focused($isInputFocused)
                            .submitLabel(.send)
                            .onSubmit {
                                sendCurrentDraft()
                            }

                        Button {
                            sendCurrentDraft()
                        } label: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(canSend ? Color.indigo : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                    }

                    Text(viewModel.footerMessage)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(.thinMaterial)
                .contentShape(Rectangle())
                .onTapGesture {
                    isInputFocused = false
                }
            }
            .navigationTitle("App Assistant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var canSend: Bool {
        !viewModel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !viewModel.isResponding
    }

    private func sendCurrentDraft() {
        guard canSend else { return }
        isInputFocused = false
        viewModel.sendDraft(context: chatContext)
    }

    private var chatContext: AppChatContext {
        AppChatContext(
            accounts: accounts,
            w2Records: w2Records,
            taxReturns: taxReturns,
            otherIncomes: otherIncomes
        )
    }

    private func scrollToLatest(with proxy: ScrollViewProxy) {
        guard let lastMessageID = viewModel.messages.last?.id else { return }
        withAnimation {
            proxy.scrollTo(lastMessageID, anchor: .bottom)
        }
    }
}

private struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .assistant {
                bubble
                Spacer(minLength: 44)
            } else {
                Spacer(minLength: 44)
                bubble
            }
        }
    }

    private var bubble: some View {
        Text(message.content)
            .font(.body)
            .foregroundStyle(message.role == .assistant ? Color.primary : Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(message.role == .assistant ? Color(.secondarySystemBackground) : Color.indigo)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct ChatLauncherButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "message.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.indigo, Color.blue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .shadow(color: Color.indigo.opacity(0.3), radius: 14, x: 0, y: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open app assistant")
    }
}
