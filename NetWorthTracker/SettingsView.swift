import SwiftUI
import LocalAuthentication
import Combine
import UserNotifications

class AppSettings: ObservableObject {
    @Published var isFaceIDEnabled: Bool {
        didSet { UserDefaults.standard.set(isFaceIDEnabled, forKey: "isFaceIDEnabled") }
    }
    @Published var isUnlocked: Bool = false

    init() {
        self.isFaceIDEnabled = UserDefaults.standard.bool(forKey: "isFaceIDEnabled")
        // If Face ID not enabled, app is unlocked by default
        self.isUnlocked = !UserDefaults.standard.bool(forKey: "isFaceIDEnabled")
    }

    func authenticate() {
        let context = LAContext()
        var error: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            isUnlocked = false
            return
        }

        context.evaluatePolicy(.deviceOwnerAuthentication,
                               localizedReason: "Unlock NetWorthTracker") { success, _ in
            DispatchQueue.main.async {
                self.isUnlocked = success
            }
        }
    }

    func updateSecurityLockState() {
        isUnlocked = !isFaceIDEnabled
    }

    func relockIfNeeded() {
        guard isFaceIDEnabled else { return }
        isUnlocked = false
    }

    var biometricType: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .none: return "Passcode"
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        @unknown default: return "Biometrics"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var appSettings: AppSettings
    @EnvironmentObject var storeManager: StoreManager
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var notificationService = NotificationService.shared
    @State private var showingPaywall = false
    @State private var showingRestoreAlert = false
    @State private var restoreAlertTitle = ""
    @State private var restoreAlertMessage = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Subscription")) {
                    HStack {
                        Text("Status")
                        Spacer()
                        Text(storeManager.isPremium ? "Premium" : "Free")
                            .foregroundStyle(storeManager.isPremium ? .green : .secondary)
                            .fontWeight(.semibold)
                    }
                    if !storeManager.isPremium {
                        Button {
                            showingPaywall = true
                        } label: {
                            Label("Upgrade to Premium", systemImage: "crown.fill")
                                .foregroundStyle(.indigo)
                        }
                    }
                    Button {
                        Task {
                            await storeManager.restore()
                            if storeManager.isPremium {
                                restoreAlertTitle = "Purchases Restored"
                                restoreAlertMessage = "Premium features are now unlocked."
                            } else if let error = storeManager.purchaseError {
                                restoreAlertTitle = "Restore Failed"
                                restoreAlertMessage = error
                                storeManager.purchaseError = nil
                            } else {
                                restoreAlertTitle = "No Purchases Found"
                                restoreAlertMessage = "We couldn't find any previous purchases for this Apple ID."
                            }
                            showingRestoreAlert = true
                        }
                    } label: {
                        Text("Restore Purchases")
                            .foregroundStyle(.indigo)
                    }
                }

                Section(header: Text("Security")) {
                    Toggle(isOn: $appSettings.isFaceIDEnabled) {
                        Label(appSettings.biometricType, systemImage: biometricIcon)
                    }
                    .onChange(of: appSettings.isFaceIDEnabled) { _, _ in
                        appSettings.updateSecurityLockState()
                    }
                    Text("Require \(appSettings.biometricType) to open the app")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section(header: Text("Reminders")) {
                    NavigationLink {
                        ReminderSettingsView()
                    } label: {
                        HStack {
                            Image(systemName: "bell.fill")
                                .foregroundStyle(.indigo)
                                .frame(width: 24)
                            Text("Update Reminders")
                            Spacer()
                            if notificationService.isEnabled {
                                Text(notificationService.frequency.rawValue)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Off")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section(header: Text("Help")) {
                    NavigationLink {
                        HelpView()
                    } label: {
                        HStack {
                            Image(systemName: "questionmark.circle.fill")
                                .foregroundStyle(.indigo)
                                .frame(width: 24)
                            Text("Help & Support")
                        }
                    }
                }

                Section(header: Text("About")) {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingPaywall) {
                PaywallView()
            }
            .alert(restoreAlertTitle, isPresented: $showingRestoreAlert) {
                Button("OK") { }
            } message: {
                Text(restoreAlertMessage)
            }
        }
    }

    private var biometricIcon: String {
        switch appSettings.biometricType {
        case "Face ID": return "faceid"
        case "Touch ID": return "touchid"
        default: return "lock.shield"
        }
    }
}

struct LockScreenView: View {
    @EnvironmentObject var appSettings: AppSettings

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 64))
                .foregroundStyle(.indigo)

            Text("NetWorthTracker")
                .font(.title2.weight(.bold))

            Text("Tap to unlock with \(appSettings.biometricType)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                appSettings.authenticate()
            } label: {
                Label("Unlock", systemImage: "faceid")
                    .font(.headline)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 12)
                    .background(Color.indigo)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
        }
        .onAppear {
            appSettings.authenticate()
        }
    }
}


// MARK: - Help Topic Detail

struct HelpTopicDetailView: View {
    let topic: HelpTopic
    @State private var showingChat = false
    @State private var expandedQuestions: Set<String> = []

    private let assistant = AppHelpAssistant()

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(topic.title)
                        .font(.title2.weight(.bold))

                    Text(topic.answer)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !topic.suggestions.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Common Questions")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 8)

                            ForEach(topic.suggestions, id: \.self) { question in
                                QuestionAccordion(
                                    question: question,
                                    answer: assistant.respond(to: question).message,
                                    isExpanded: expandedQuestions.contains(question)
                                ) {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        if expandedQuestions.contains(question) {
                                            expandedQuestions.remove(question)
                                        } else {
                                            expandedQuestions.insert(question)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Spacer(minLength: 80)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            ChatFloatingButton {
                showingChat = true
            }
            .padding()
        }
        .navigationTitle(topic.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingChat) {
            AppChatView()
        }
    }
}

// MARK: - Question Accordion

struct QuestionAccordion: View {
    let question: String
    let answer: String
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "questionmark.bubble")
                        .font(.caption)
                        .foregroundStyle(.indigo)
                        .padding(.top, 2)
                    Text(question)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Text(answer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)
                    .padding(.bottom, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
        }
    }
}

// MARK: - Chat Floating Button

struct ChatFloatingButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "message.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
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
                .shadow(color: Color.indigo.opacity(0.3), radius: 10, x: 0, y: 5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Chat Assistant")
    }
}

// MARK: - Feedback

struct FeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var feedbackText: String = ""
    @State private var showingMailUnavailable = false
    @State private var showingThanks = false

    // Private — not visible to user
    private let recipientEmail = "kotha_vishal@yahoo.com"

    private var isValid: Bool {
        !feedbackText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Send Feedback"), footer: Text("Your feedback helps improve the app. We'll get back to you if needed.")) {
                    TextEditor(text: $feedbackText)
                        .frame(minHeight: 180)
                        .overlay(alignment: .topLeading) {
                            if feedbackText.isEmpty {
                                Text("Tell us what you think, report a bug, or suggest a feature...")
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 8)
                                    .padding(.leading, 4)
                                    .allowsHitTesting(false)
                            }
                        }
                }
            }
            .navigationTitle("Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        sendFeedback()
                    }
                    .disabled(!isValid)
                }
            }
            .alert("Mail Unavailable", isPresented: $showingMailUnavailable) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Please set up the Mail app on your device to send feedback, or copy your message and email us directly.")
            }
            .alert("Thanks!", isPresented: $showingThanks) {
                Button("OK") { dismiss() }
            } message: {
                Text("Your feedback has been prepared. Send it from the Mail app to complete submission.")
            }
        }
    }

    private func sendFeedback() {
        let subject = "NetWorthPath Feedback"
        let body = feedbackText
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
        let fullBody = "\(body)\n\n---\nApp Version: \(appVersion)"

        // Build mailto URL
        let encodedSubject = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? subject
        let encodedBody = fullBody.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? fullBody

        let urlString = "mailto:\(recipientEmail)?subject=\(encodedSubject)&body=\(encodedBody)"

        guard let url = URL(string: urlString) else {
            showingMailUnavailable = true
            return
        }

        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url) { success in
                if success {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showingThanks = true
                    }
                } else {
                    showingMailUnavailable = true
                }
            }
        } else {
            showingMailUnavailable = true
        }
    }
}


// MARK: - Help View

struct HelpView: View {
    @State private var showingChat = false
    @State private var showingFeedback = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            List {
                Section(header: Text("Topics")) {
                    ForEach(AppHelpRepository.topics.prefix(10)) { topic in
                        NavigationLink {
                            HelpTopicDetailView(topic: topic)
                        } label: {
                            HStack {
                                Image(systemName: helpIcon(for: topic.title))
                                    .foregroundStyle(.indigo)
                                    .frame(width: 24)
                                Text(topic.title)
                            }
                        }
                    }
                }

                Section(header: Text("Still need help?")) {
                    Button {
                        showingFeedback = true
                    } label: {
                        HStack {
                            Image(systemName: "envelope.fill")
                                .foregroundStyle(.indigo)
                                .frame(width: 24)
                            Text("Submit Feedback")
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }

            ChatFloatingButton {
                showingChat = true
            }
            .padding()
        }
        .navigationTitle("Help & Support")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingChat) {
            AppChatView()
        }
        .sheet(isPresented: $showingFeedback) {
            FeedbackView()
        }
    }

    private func helpIcon(for title: String) -> String {
        switch title {
        case "Overview": return "lightbulb.fill"
        case "Dashboard": return "chart.pie.fill"
        case "Equity": return "house.fill"
        case "Link Liability": return "link"
        case "Owners": return "person.2.fill"
        case "Insights": return "chart.bar.fill"
        case "Income": return "dollarsign.circle.fill"
        case "Import Export": return "square.and.arrow.up"
        case "Accounts": return "folder.fill"
        default: return "book.fill"
        }
    }
}


// MARK: - Reminder Settings

struct ReminderSettingsView: View {
    @ObservedObject private var service = NotificationService.shared
    @State private var authStatus: UNAuthorizationStatus = .notDetermined
    @State private var nextDate: Date? = nil
    @State private var selectedTime: Date = Date()

    var body: some View {
        Form {
            Section(header: Text("Update Reminders"), footer: reminderFooter) {
                Toggle("Enable reminders", isOn: Binding(
                    get: { service.isEnabled },
                    set: { newValue in
                        service.isEnabled = newValue
                        Task {
                            if newValue {
                                let granted = await service.requestPermission()
                                if granted {
                                    await service.scheduleReminder()
                                    nextDate = await service.nextReminderDate()
                                } else {
                                    service.isEnabled = false
                                }
                                authStatus = await service.authorizationStatus()
                            } else {
                                service.cancelAll()
                                nextDate = nil
                            }
                        }
                    }
                ))
            }

            if service.isEnabled {
                Section(header: Text("Frequency")) {
                    Picker("Remind me", selection: Binding(
                        get: { service.frequency },
                        set: { newValue in
                            service.frequency = newValue
                            Task {
                                await service.scheduleReminder()
                                nextDate = await service.nextReminderDate()
                            }
                        }
                    )) {
                        ForEach(ReminderFrequency.allCases) { freq in
                            Text(freq.rawValue).tag(freq)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                // Day selector — contextual based on frequency
                if service.frequency == .weekly || service.frequency == .biweekly {
                    Section(header: Text("Day of week")) {
                        Picker("Day", selection: Binding(
                            get: { service.dayOfWeek },
                            set: { newValue in
                                service.dayOfWeek = newValue
                                Task {
                                    await service.scheduleReminder()
                                    nextDate = await service.nextReminderDate()
                                }
                            }
                        )) {
                            ForEach(1...7, id: \.self) { day in
                                Text(NotificationService.weekdayName(day)).tag(day)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                } else {
                    Section(header: Text("Day of month"), footer: Text("Days 1–28 to ensure consistency across all months.")) {
                        Picker("Day", selection: Binding(
                            get: { service.dayOfMonth },
                            set: { newValue in
                                service.dayOfMonth = newValue
                                Task {
                                    await service.scheduleReminder()
                                    nextDate = await service.nextReminderDate()
                                }
                            }
                        )) {
                            ForEach(1...28, id: \.self) { day in
                                Text(NotificationService.ordinalDay(day)).tag(day)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }

                Section(header: Text("Time of day")) {
                    DatePicker(
                        "Deliver at",
                        selection: $selectedTime,
                        displayedComponents: .hourAndMinute
                    )
                    .onChange(of: selectedTime) { _, newValue in
                        let hour = Calendar.current.component(.hour, from: newValue)
                        service.hour = hour
                        Task {
                            await service.scheduleReminder()
                            nextDate = await service.nextReminderDate()
                        }
                    }
                }

                if let nextDate {
                    Section(header: Text("Next reminder")) {
                        HStack {
                            Image(systemName: "calendar")
                                .foregroundStyle(.indigo)
                            Text(nextDate.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline)
                        }
                    }
                }
            }

            if authStatus == .denied {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Notifications blocked", systemImage: "bell.slash.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text("Enable notifications for this app in iOS Settings to receive reminders.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Text("Open Settings")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.indigo)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            authStatus = await service.authorizationStatus()
            nextDate = await service.nextReminderDate()

            // Initialize selectedTime from stored hour
            var components = DateComponents()
            components.hour = service.hour
            components.minute = 0
            if let date = Calendar.current.date(from: components) {
                selectedTime = date
            }
        }
    }

    private var reminderFooter: Text {
        Text("Get reminded to log your latest account balances so your net worth history stays up to date.")
    }
}
