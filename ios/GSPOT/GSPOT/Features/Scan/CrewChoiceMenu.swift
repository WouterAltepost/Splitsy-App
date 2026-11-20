import SwiftUI

/// "Counts for: All my crews ▾" (phase 11): which crew a split counts for, for round points and that crew's bar
/// crowns. All my crews is the default. On the scan result (with 2+ crews) and in the scan detail.
struct CrewChoiceMenu: View {
    let crews: [Crew]
    /// Nil = all my crews.
    let selection: UUID?
    var isSaving = false
    var error: String?
    let onSelect: (UUID?) -> Void

    private var title: String {
        guard let selection, let crew = crews.first(where: { $0.id == selection }) else { return "All my crews" }
        return "\(crew.emoji) \(crew.name)"
    }

    var body: some View {
        VStack(spacing: Spacing.xxs) {
            Menu {
                Picker("Counts for", selection: Binding(get: { selection }, set: { onSelect($0) })) {
                    Label("All my crews", systemImage: "person.3").tag(UUID?.none)
                    ForEach(crews) { crew in
                        Text("\(crew.emoji) \(crew.name)").tag(Optional(crew.id))
                    }
                }
            } label: {
                HStack(spacing: Spacing.xs) {
                    Text("Counts for:")
                        .foregroundStyle(.foamMuted)
                    Text(title)
                        .foregroundStyle(.foam)
                        .lineLimit(1)
                    if isSaving {
                        ProgressView().controlSize(.mini).tint(.foam)
                    } else {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.foamMuted)
                    }
                }
                .textStyle(.callout)
                .padding(.horizontal, Spacing.s)
                .frame(minHeight: Spacing.minTouchTarget)
                .glassEffect(.regular.interactive(), in: Capsule())
            }
            .disabled(isSaving)
            .accessibilityLabel("Counts for: \(title)")
            .accessibilityHint("Choose which crew this split counts for")

            if let error {
                Text(error)
                    .textStyle(.caption)
                    .foregroundStyle(.ruby)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

#Preview {
    CrewChoiceMenu(crews: Crew.samples, selection: nil) { _ in }
        .padding()
        .screenBackground()
        .preferredColorScheme(.dark)
}
