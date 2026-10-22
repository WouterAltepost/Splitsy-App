import SwiftUI

/// Placeholder until phase 02 brings the real profile. Holds the DEBUG settings entry point.
struct ProfilePlaceholderView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        NavigationStack {
            EmptyState(
                systemImage: "person.crop.circle",
                title: "Your profile",
                message: "Your best splits and scan history will live here."
            )
            .screenBackground()
            .navigationTitle("Profile")
            #if DEBUG
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        DebugSettingsView(model: DebugSettingsModel(health: environment.health))
                    } label: {
                        Image(systemName: "ladybug")
                    }
                    .accessibilityLabel("Debug settings")
                }
            }
            #endif
        }
    }
}

#Preview {
    ProfilePlaceholderView()
        .previewEnvironment()
}
