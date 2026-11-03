import SwiftUI

/// The loading screen: a pint is poured. It takes over from the system launch screen, which draws the same
/// empty glass (`LaunchMark`, rendered by `Tools/make-app-icon.swift` at `markWidth`) in the exact centre,
/// so the hand-off is seamless. Stout pours in as a tan surge, settles into dark stout under a cream head,
/// the gold line draws across the split, and the wordmark appears. About 1.7 s in all (`pourDuration`).
struct LaunchView: View {
    var errorMessage: String?
    var retry: (() -> Void)?

    /// Must match the width `LaunchMark` was rendered at.
    static let markWidth: CGFloat = 96
    /// How long the pour takes; `RootView` keeps the loading screen up at least this long.
    static let pourDuration: Duration = .seconds(1.75)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var showsWordmark = false
    @State private var showsProgress = false
    @State private var finished = false

    private var markHeight: CGFloat { Self.markWidth / PintMark.aspectRatio }

    var body: some View {
        let wordmarkOffset = markHeight / 2 + Spacing.l
        return ZStack {
            Color.stout.ignoresSafeArea()

            // Centred on the whole screen, safe areas ignored, exactly like the system launch image.
            TimelineView(.animation(paused: finished || start == nil)) { timeline in
                pour(at: start.map { timeline.date.timeIntervalSince($0) })
            }
            .frame(width: Self.markWidth, height: markHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()

            // The wordmark's top sits just under the centred pint.
            Color.clear
                .overlay(alignment: .center) {
                    VStack(spacing: Spacing.m) {
                        Text("Splitsy")
                            .textStyle(.title)
                            .tracking(2)
                            .foregroundStyle(.foam)
                            .opacity(showsWordmark ? 1 : 0)
                            .offset(y: showsWordmark || reduceMotion ? 0 : 8)
                        if errorMessage == nil {
                            ProgressView()
                                .tint(.foamMuted)
                                .opacity(showsProgress ? 1 : 0)
                        }
                    }
                    .alignmentGuide(VerticalAlignment.center) { d in d[.top] - wordmarkOffset }
                }
                .ignoresSafeArea()

            if let errorMessage {
                VStack(spacing: Spacing.s) {
                    Spacer()
                    Text("Couldn't load your profile")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    ErrorBanner(message: errorMessage, retry: retry)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.xl)
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(errorMessage == nil ? "Splitsy is loading" : "Splitsy couldn't load your profile")
        .task { await play() }
    }

    // MARK: The pour

    /// One frame of the pour, `t` seconds in. Nil (Reduce Motion, an error, or before it starts) is the settled pint.
    @ViewBuilder
    private func pour(at t: TimeInterval?) -> some View {
        if let t, !finished {
            let fill = ease(t, 0.22, 0.88, curve: easeOut)
            let settle = ease(t, 0.78, 1.5, curve: easeInOut)
            let line = ease(t, 1.32, 1.66, curve: easeOut)
            PintMark(fill: fill, settle: settle, lineProgress: line, bubbleTime: t)
                // The stream starts well above the glass, so it gets a taller canvas of its own (Canvas clips).
                .overlay(alignment: .bottom) {
                    Canvas { context, size in drawStream(in: &context, size: size, t: t, fill: fill) }
                        .frame(height: markHeight * 1.7)
                        .allowsHitTesting(false)
                }
        } else if start == nil, !reduceMotion, errorMessage == nil {
            // The first frame, before `play` starts the clock: the empty glass of the system launch screen.
            PintMark(fill: 0, settle: 0, lineProgress: 0)
        } else {
            PintMark()
        }
    }

    /// The stream of stout from above: it falls into the glass, pours while the level rises, then its tail drops in.
    private func drawStream(in context: inout GraphicsContext, size: CGSize, t: TimeInterval, fill: CGFloat) {
        // The pint's frame sits at the bottom of this taller canvas.
        let glass = PintMark.glassRect(in: CGSize(width: size.width, height: markHeight))
            .offsetBy(dx: 0, dy: size.height - markHeight)
        let liquidBottom = glass.minY + glass.height * 0.92
        let surface = liquidBottom - fill * (liquidBottom - glass.minY)
        let origin = glass.minY - glass.height * 0.55
        let head = origin + (liquidBottom - origin) * ease(t, 0.06, 0.22, curve: easeIn)
        let tail = origin + (surface - origin) * ease(t, 0.84, 0.98, curve: easeIn)
        let bottom = min(head, surface)
        guard t > 0.06, bottom > tail + 1 else { return }

        let width = glass.width * 0.07
        let stream = Path(roundedRect: CGRect(x: glass.midX - width / 2, y: tail, width: width, height: bottom - tail), cornerRadius: width / 2)
        // Fades in from nothing at the top, so it seems to come from a tap above the screen.
        context.fill(stream, with: .linearGradient(
            Gradient(stops: [
                .init(color: PintColor.surgeDark.opacity(0), location: 0),
                .init(color: PintColor.surgeDark, location: 0.35),
                .init(color: PintColor.surgeLight, location: 1),
            ]),
            startPoint: CGPoint(x: 0, y: origin), endPoint: CGPoint(x: 0, y: liquidBottom)
        ))
    }

    private func play() async {
        guard !reduceMotion, errorMessage == nil else {
            withAnimation(Motion.fade) { showsWordmark = true }
            withAnimation(Motion.fade.delay(1.2)) { showsProgress = true }
            return
        }
        start = .now
        try? await Task.sleep(for: .milliseconds(1400))
        withAnimation(Motion.standard) { showsWordmark = true }
        try? await Task.sleep(for: .milliseconds(450))
        finished = true
        // A spinner only if loading takes a while longer.
        withAnimation(Motion.fade.delay(0.8)) { showsProgress = true }
    }

    // MARK: Timing

    /// 0 before `from`, 1 after `to`, eased in between.
    private func ease(_ t: TimeInterval, _ from: TimeInterval, _ to: TimeInterval, curve: (Double) -> Double) -> CGFloat {
        CGFloat(curve(min(max((t - from) / (to - from), 0), 1)))
    }

    private func easeIn(_ x: Double) -> Double { x * x }
    private func easeOut(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
    private func easeInOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
}

#Preview("Launching") {
    LaunchView()
}

#Preview("Failed") {
    LaunchView(errorMessage: "You're offline. Check your connection and try again.") {}
}
