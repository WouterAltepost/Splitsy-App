import SwiftUI

/// The scan reveal from docs/DESIGN.md, about 1.8 s, driven by one stage counter:
/// target line draws → measured line draws → score counts up → tier badge springs in (+ haptic) → perfect extras.
/// Under Reduce Motion everything fades in at once.
struct ScanResultView<Extra: View>: View {
    let scan: Scan
    let display: ScanDisplay?
    let photo: UIImage
    let onDone: () -> Void
    /// Under the message: "Counts for" when the person is in two or more crews (phase 11).
    @ViewBuilder var extra: Extra

    private enum Stage: Int, Comparable {
        case photo, target, measured, counting, badge, celebrate

        static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: Stage = .photo
    @State private var shownScore = 0
    @State private var perfectPulses = 0

    private var finalScore: Int { scan.score ?? 0 }
    private var tier: Tier { scan.tier ?? .miss }
    private var isPerfect: Bool { tier == .perfect }
    private var message: String? { display?.message ?? ScanCopy.message(for: scan) }

    var body: some View {
        VStack(spacing: Spacing.m) {
            ScanPhotoStage(image: photo) {
                if let lines = scan.overlayLines {
                    ScanPhotoOverlay(
                        targetY: lines.target,
                        measuredY: lines.measured,
                        targetProgress: stage >= .target ? 1 : 0,
                        measuredProgress: stage >= .measured ? 1 : 0
                    )
                    .opacity(stage >= .target ? 1 : 0)
                }
            }
            .padding(.top, Spacing.xxl)
            .frame(minHeight: 160)

            // Laid out first, so at large text sizes it scrolls instead of squeezing the photo to nothing.
            ViewThatFits(in: .vertical) {
                summary
                ScrollView { summary }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.horizontal, Spacing.screen)
            .layoutPriority(1)
        }
        .padding(.bottom, Spacing.s)
        .overlay {
            if isPerfect, stage >= .celebrate, !reduceMotion {
                FoamBurst().allowsHitTesting(false)
            }
        }
        .sensoryFeedback(Haptics.result, trigger: stage) { _, new in new == .badge && !isPerfect }
        .sensoryFeedback(Haptics.perfect, trigger: perfectPulses)
        .task { await reveal() }
    }

    private var summary: some View {
        VStack(spacing: Spacing.s) {
            Text(shownScore, format: .number)
                .textStyle(.scoreHuge)
                .foregroundStyle(tier.color)
                .contentTransition(.numericText(value: Double(shownScore)))
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .opacity(stage >= .counting ? 1 : 0)
                .accessibilityLabel(tier.spokenScore(finalScore))

            HStack(spacing: Spacing.xs) {
                // Already part of the score's spoken label.
                TierLabel(tier: tier)
                    .accessibilityHidden(true)
                if scan.isUnbranded { NoGBadge() }
            }
            .scaleEffect(stage >= .badge || reduceMotion ? 1 : 0.6)
            .opacity(stage >= .badge ? 1 : 0)

            if let message {
                Text(message)
                    .textStyle(.body)
                    .foregroundStyle(.foamMuted)
                    .multilineTextAlignment(.center)
                    .opacity(stage >= .badge ? 1 : 0)
            }

            if !scan.atBar {
                Label(ScanCopy.notAtBar, systemImage: "info.circle")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .opacity(stage >= .badge ? 1 : 0)
            }

            extra
                .opacity(stage >= .badge ? 1 : 0)
                .disabled(stage < .badge)

            PrimaryButton("Done", action: onDone)
                .padding(.top, Spacing.xs)
                .opacity(stage >= .badge ? 1 : 0)
                .disabled(stage < .badge)
        }
        .frame(maxWidth: .infinity)
    }

    private func reveal() async {
        if reduceMotion {
            shownScore = finalScore
            withAnimation(Motion.fade) { stage = .celebrate }
            if isPerfect { await pulsePerfect() }
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.easeInOut(duration: 0.4)) { stage = .target }
        try? await Task.sleep(for: .milliseconds(400))
        withAnimation(.easeInOut(duration: 0.4)) { stage = .measured }
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(Motion.quick) { stage = .counting }
        await countUp(over: .milliseconds(600))
        withAnimation(Motion.playful) { stage = .badge }
        if isPerfect {
            await pulsePerfect()
            withAnimation(Motion.standard) { stage = .celebrate }
        }
    }

    private func countUp(over duration: Duration) async {
        let steps = 20
        for step in 1...steps {
            guard !Task.isCancelled else { return }
            let value = Int((Double(finalScore) * Double(step) / Double(steps)).rounded())
            withAnimation(.linear(duration: 0.03)) { shownScore = value }
            try? await Task.sleep(for: duration / steps)
        }
    }

    /// Two heavy impacts for a perfect score.
    private func pulsePerfect() async {
        perfectPulses += 1
        try? await Task.sleep(for: .milliseconds(140))
        perfectPulses += 1
    }
}

extension ScanResultView where Extra == EmptyView {
    init(scan: Scan, display: ScanDisplay?, photo: UIImage, onDone: @escaping () -> Void) {
        self.init(scan: scan, display: display, photo: photo, onDone: onDone) { EmptyView() }
    }
}

#Preview("Excellent") {
    ScanResultView(scan: .sample(), display: nil, photo: SamplePintImage.uiImage, onDone: {})
        .screenBackground()
        .preferredColorScheme(.dark)
}

#Preview("Perfect, not at a bar") {
    ScanResultView(
        scan: .sample(score: 100, tier: .perfect, direction: .on, offsetRatio: 0.01, atBar: false),
        display: nil,
        photo: SamplePintImage.uiImage,
        onDone: {}
    )
    .screenBackground()
    .preferredColorScheme(.dark)
}

#Preview("Counts for") {
    ScanResultView(scan: .sample(), display: nil, photo: SamplePintImage.uiImage, onDone: {}) {
        CrewChoiceMenu(crews: Crew.samples, selection: nil, isSaving: false, error: nil) { _ in }
    }
    .screenBackground()
    .preferredColorScheme(.dark)
}
