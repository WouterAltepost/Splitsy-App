import SwiftUI

/// Placeholder until phase 05 brings crews and competitions.
struct GroupsPlaceholderView: View {
    var body: some View {
        NavigationStack {
            EmptyState(
                systemImage: "person.3",
                title: "Crews are coming",
                message: "Start a crew, set a prize and see who splits the G best."
            )
            .screenBackground()
            .navigationTitle("Groups")
        }
    }
}

#Preview {
    GroupsPlaceholderView()
        .previewEnvironment()
}
