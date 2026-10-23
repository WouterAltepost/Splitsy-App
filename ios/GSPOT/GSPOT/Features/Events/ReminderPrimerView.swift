import SwiftUI

/// Shown once, right after the first Going: why GSPOT wants to send notifications, before the system asks.
struct ReminderPrimerView: View {
    let onAllow: () -> Void
    let onNotNow: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 44

    var body: some View {
        VStack(spacing: Spacing.l) {
            Image(systemName: "bell.badge")
                .font(.system(size: symbolSize))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.foam)
                .accessibilityHidden(true)
                .padding(.top, Spacing.l)

            VStack(spacing: Spacing.xs) {
                Text("Get a reminder an hour before")
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                Text("Only for plans you said Going to. If you change your mind or the plan is cancelled, the reminder goes too.")
                    .textStyle(.body)
                    .foregroundStyle(.foamMuted)
            }
            .multilineTextAlignment(.center)

            Spacer(minLength: 0)

            VStack(spacing: Spacing.xs) {
                PrimaryButton("Turn on reminders", systemImage: "bell", action: onAllow)
                Button("Not now", action: onNotNow)
                    .textStyle(.headline)
                    .foregroundStyle(.foamMuted)
                    .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.bottom, Spacing.m)
        .presentationDetents([.medium])
        .presentationBackground(Color.surfaceRaised)
        .interactiveDismissDisabled()
    }
}

#Preview {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            ReminderPrimerView(onAllow: {}, onNotNow: {})
        }
        .preferredColorScheme(.dark)
}
