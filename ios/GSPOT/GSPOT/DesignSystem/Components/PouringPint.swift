import SwiftUI

/// The app's pint being poured, once, when it appears: stout rises as a tan surge, settles under a cream head,
/// and the gold line draws across the split. The loading screen's pour without the stream, for heroes such as
/// the log in screen. Reduce Motion shows the settled pint.
struct PouringPint: View {
    var delay: TimeInterval = 0.15
    /// How long the pour takes, start to gold line.
    static let duration: TimeInterval = 1.7

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(paused: finished || start == nil)) { timeline in
            frame(at: start.map { timeline.date.timeIntervalSince($0) - delay })
        }
        .aspectRatio(PintMark.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else {
                finished = true
                return
            }
            start = .now
            try? await Task.sleep(for: .seconds(delay + Self.duration + 0.1))
            finished = true
        }
    }

    @ViewBuilder
    private func frame(at t: TimeInterval?) -> some View {
        if finished || reduceMotion {
            PintMark()
        } else if let t, t > 0 {
            PintMark(
                fill: ease(t, 0, 0.75, curve: easeOut),
                settle: ease(t, 0.6, 1.35, curve: easeInOut),
                lineProgress: ease(t, 1.25, Self.duration, curve: easeOut),
                bubbleTime: t
            )
        } else {
            PintMark(fill: 0, settle: 0, lineProgress: 0)
        }
    }

    private func ease(_ t: TimeInterval, _ from: TimeInterval, _ to: TimeInterval, curve: (Double) -> Double) -> CGFloat {
        CGFloat(curve(min(max((t - from) / (to - from), 0), 1)))
    }

    private func easeOut(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
    private func easeInOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
}

#Preview {
    PouringPint()
        .frame(width: 120)
        .padding()
        .screenBackground()
}
