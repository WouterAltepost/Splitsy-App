import SwiftUI

/// The scan reveal from docs/DESIGN.md, about 1.8 s, driven by one stage counter:
/// target line draws → measured line draws → score counts up → tier badge springs in (+ haptic) → perfect extras.
/// Under Reduce Motion everything fades in at once.
struct ScanResultView: View {
    let scan: Scan
    let display: ScanDisplay?
    let photo: UIImage
    let onDone: () -> Void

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

            summary
                .padding(.horizontal, Spacing.screen)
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
                .opacity(stage >= .counting ? 1 : 0)
                .accessibilityLabel("Score \(finalScore)")

            HStack(spacing: Spacing.xs) {
                TierLabel(tier: tier)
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

/// A short burst of cream bubbles from the middle of the screen, for a perfect split.
private struct FoamBurst: View {
    @State private var start = Date.now
    @State private var particles = (0..<36).map { _ in
        (angle: Double.random(in: 0..<(2 * .pi)), speed: Double.random(in: 120...320), radius: Double.random(in: 2...6))
    }

    private let duration: TimeInterval = 1.2

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t < duration else { return }
                let progress = t / duration
                let center = CGPoint(x: size.width / 2, y: size.height * 0.62)
                for p in particles {
                    let distance = p.speed * t * (1 - progress * 0.4)
                    let point = CGPoint(x: center.x + cos(p.angle) * distance, y: center.y + sin(p.angle) * distance)
                    let r = p.radius * (1 - progress * 0.5)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                        with: .color(Color.foam.opacity(0.85 * (1 - progress)))
                    )
                }
            }
        }
        .accessibilityHidden(true)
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
