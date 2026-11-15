import SwiftUI

/// DESIGN.md key moment 3: the crown drops in, the winner's avatar gets its gold ring, foam bursts and the prize
/// shows. Shown once per competition per device. Tap anywhere to dismiss.
struct WinnerCelebrationView: View {
    let past: PastCompetition
    let me: UUID
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var phase = 0
    @ScaledMetric(relativeTo: .largeTitle) private var crownSize: CGFloat = 44

    var body: some View {
        ZStack {
            Color.stout.ignoresSafeArea()
            RadialGradient(colors: [Color.gold.opacity(0.18), .clear], center: .init(x: 0.5, y: 0.36), startRadius: 10, endRadius: 360)
                .ignoresSafeArea()
                .opacity(phase >= 1 ? 1 : 0)

            if phase >= 2, !reduceMotion {
                FoamBurst(origin: UnitPoint(x: 0.5, y: 0.34), particleCount: 48)
                    .ignoresSafeArea()
            }

            // Scrolls at large text sizes; centred when it fits. Taps still reach the dismiss gesture below.
            ScrollView {
                VStack(spacing: Spacing.l) {
                    ZStack(alignment: .top) {
                        avatars
                            .padding(.top, crownSize - 10)
                        Image(systemName: "crown.fill")
                            .font(.system(size: crownSize))
                            .foregroundStyle(LinearGradient(colors: [.goldGlow, .gold], startPoint: .top, endPoint: .bottom))
                            .offset(y: phase >= 1 || reduceMotion ? 0 : -260)
                            .opacity(phase >= 1 ? 1 : 0)
                            .accessibilityHidden(true)
                    }

                    VStack(spacing: Spacing.xs) {
                        Text(CompetitionCopy.winnerHeadline(past.winners, me: me))
                            .textStyle(.display)
                            .foregroundStyle(.foam)
                            .multilineTextAlignment(.center)
                        Text(past.competition.isOngoing ? "Ongoing leaderboard" : past.competition.title)
                            .textStyle(.title)
                            .foregroundStyle(.foamMuted)
                            .multilineTextAlignment(.center)
                        if let points = past.winners.first?.points {
                            Text(CompetitionCopy.pointsPhrase(points))
                                .textStyle(.scoreSmall)
                                .foregroundStyle(.gold)
                        }
                    }
                    .opacity(phase >= 2 ? 1 : 0)
                    .offset(y: phase >= 2 || reduceMotion ? 0 : 16)

                    Card {
                        HStack(alignment: .top, spacing: Spacing.s) {
                            Image(systemName: "gift.fill")
                                .font(.title3)
                                .foregroundStyle(.gold)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Prize")
                                    .textStyle(.caption)
                                    .foregroundStyle(.foamMuted)
                                    .textCase(.uppercase)
                                Text(past.competition.prizeLabel)
                                    .textStyle(.headline)
                                    .foregroundStyle(.foam)
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.xl)
                    .opacity(phase >= 3 ? 1 : 0)
                    .offset(y: phase >= 3 || reduceMotion ? 0 : 16)

                    // At accessibility sizes the content scrolls, so the hint scrolls with it instead of covering the prize.
                    if dynamicTypeSize.isAccessibilitySize { tapHint }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.l)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
            .safeAreaInset(edge: .bottom) {
                if !dynamicTypeSize.isAccessibilitySize {
                    tapHint.padding(.bottom, Spacing.l)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .sensoryFeedback(Haptics.success, trigger: phase) { _, phase in phase == 1 }
        .sensoryFeedback(Haptics.perfect, trigger: phase) { _, phase in phase == 2 }
        .task { await play() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Double-tap to continue")
    }

    private var tapHint: some View {
        Text("Tap to continue")
            .textStyle(.caption)
            .foregroundStyle(.foamMuted)
            .opacity(phase >= 3 ? 1 : 0)
    }

    private var avatars: some View {
        HStack(spacing: -Spacing.m) {
            ForEach(past.winners.prefix(3)) { winner in
                Avatar(name: winner.displayName, color: winner.avatarColor, photoPath: winner.avatarPath, size: .l, showsWinnerRing: phase >= 1)
                    .overlay { Circle().stroke(.stout, lineWidth: 3) }
            }
        }
        .scaleEffect(phase >= 1 || reduceMotion ? 1 : 0.8)
    }

    private func play() async {
        let steps: [(Int, Duration)] = [(1, .milliseconds(250)), (2, .milliseconds(450)), (3, .milliseconds(400))]
        for (step, delay) in steps {
            try? await Task.sleep(for: delay)
            withAnimation(Motion.respecting(reduceMotion, Motion.playful)) { phase = step }
        }
    }
}

#Preview("Someone else won") {
    WinnerCelebrationView(past: PastCompetition.samples[0], me: Profile.sample.id) {}
        .preferredColorScheme(.dark)
}

#Preview("You won") {
    WinnerCelebrationView(past: PastCompetition.samples[0], me: Profile.crewSamples[2].id) {}
        .preferredColorScheme(.dark)
}
