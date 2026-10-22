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
    private let health: any HealthCheckService

    init(health: any HealthCheckService) {
        self.health = health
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

/// DEBUG-only tools: the Component Gallery and a backend connectivity check.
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
        }
        .scrollContentBackground(.hidden)
        .background(Color.stout.ignoresSafeArea())
        .navigationTitle("Debug")
        .task {
            if model.pingState == .idle { await model.ping() }
        }
        .animation(Motion.standard, value: model.pingState)
        .sensoryFeedback(trigger: model.pingState) { _, state in
            switch state {
            case .success: .success
            case .failure: nil // ErrorBanner plays the error haptic.
            default: nil
            }
        }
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
