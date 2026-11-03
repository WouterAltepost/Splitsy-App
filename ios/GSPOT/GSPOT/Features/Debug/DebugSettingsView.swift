#if DEBUG
import SwiftUI

@Observable @MainActor
final class DebugSettingsModel {
    enum PingState: Equatable {
        case idle
        case loading
        case success(Duration)
        case failure(String)
    }

    private(set) var pingState: PingState = .idle
    /// `nil` until loaded.
    private(set) var reminders: [Reminder]?
    private(set) var reminderAuthorization: ReminderAuthorization?
    private let health: any HealthCheckService
    private let eventReminders: EventReminders?

    init(health: any HealthCheckService, reminders: EventReminders? = nil) {
        self.health = health
        self.eventReminders = reminders
    }

    func loadReminders() async {
        guard let eventReminders else { return }
        await eventReminders.refreshAuthorization()
        reminderAuthorization = eventReminders.authorization
        reminders = await eventReminders.pending()
    }

    func ping() async {
        pingState = .loading
        do {
            pingState = .success(try await health.ping())
        } catch {
            pingState = .failure(error.localizedDescription)
        }
    }
}

/// DEBUG-only tools: the Component Gallery, a backend connectivity check and the scheduled event reminders.
struct DebugSettingsView: View {
    @State private var model: DebugSettingsModel

    init(model: DebugSettingsModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        List {
            Section("Design") {
                NavigationLink("Component Gallery") {
                    ComponentGalleryView()
                }
            }

            Section {
                Button {
                    Task { await model.ping() }
                } label: {
                    HStack {
                        Text("Ping Supabase")
                            .foregroundStyle(.foam)
                        Spacer()
                        pingStatus
                    }
                }
                .disabled(model.pingState == .loading)

                if case .failure(let message) = model.pingState {
                    ErrorBanner(message: message) {
                        Task { await model.ping() }
                    }
                    .listRowInsets(EdgeInsets(top: Spacing.xs, leading: Spacing.m, bottom: Spacing.xs, trailing: Spacing.m))
                }
            } header: {
                Text("Backend")
            } footer: {
                Text("Calls the auth health endpoint with the publishable key.")
            }

            Section {
                switch model.reminders {
                case nil:
                    ProgressView()
                case let reminders? where reminders.isEmpty:
                    Text("Nothing scheduled.")
                        .foregroundStyle(.foamMuted)
                case let reminders?:
                    ForEach(reminders) { reminder in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reminder.title)
                                .foregroundStyle(.foam)
                            Text("Fires \(reminder.fireDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().second()))")
                                .textStyle(.callout)
                                .foregroundStyle(.foamMuted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Button("Reload") { Task { await model.loadReminders() } }
            } header: {
                Text("Pending reminders")
            } footer: {
                Text(reminderFooter)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.stout.ignoresSafeArea())
        .navigationTitle("Debug")
        .task {
            if model.pingState == .idle { await model.ping() }
        }
        .task { await model.loadReminders() }
        .animation(Motion.standard, value: model.pingState)
        .sensoryFeedback(trigger: model.pingState) { _, state in
            switch state {
            case .success: .success
            case .failure: nil // ErrorBanner plays the error haptic.
            default: nil
            }
        }
    }

    private var reminderFooter: String {
        let permission = switch model.reminderAuthorization {
        case .allowed: "Notifications allowed."
        case .denied: "Notifications are off for Splitsy in Settings."
        case .notDetermined: "Notifications not asked yet."
        case nil: ""
        }
        return "Local reminders, 1 hour before plans you're going to. \(permission)"
    }

    @ViewBuilder
    private var pingStatus: some View {
        switch model.pingState {
        case .idle:
            EmptyView()
        case .loading:
            ProgressView()
        case .success(let duration):
            Label("\(duration.formatted(.units(allowed: [.milliseconds], width: .abbreviated)))", systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.moss)
                .textStyle(.callout)
        case .failure:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.ruby)
                .accessibilityLabel("Failed")
        }
    }
}

#Preview("Success") {
    NavigationStack {
        DebugSettingsView(model: DebugSettingsModel(health: MockHealthCheckService()))
    }
    .preferredColorScheme(.dark)
}

#Preview("Failure") {
    NavigationStack {
        DebugSettingsView(model: DebugSettingsModel(health: MockHealthCheckService(result: .failure(URLError(.notConnectedToInternet)))))
    }
    .preferredColorScheme(.dark)
}
#endif
