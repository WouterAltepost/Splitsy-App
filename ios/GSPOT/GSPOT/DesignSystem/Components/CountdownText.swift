import SwiftUI

/// A live countdown to `target` that ticks every second with the numeric text transition (a plain fade under Reduce Motion).
/// Shows `endedText` once the target has passed. Style it with `.textStyle(...)` from outside.
struct CountdownText: View {
    let target: Date
    var prefix: String?
    var endedText = "Ended"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = Int(target.timeIntervalSince(context.date).rounded(.up))
            Text(text(for: remaining))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                .animation(Motion.quick, value: remaining)
        }
    }

    private func text(for remaining: Int) -> String {
        guard remaining > 0 else { return endedText }
        let formatted = Self.format(seconds: remaining)
        return prefix.map { "\($0) \(formatted)" } ?? formatted
    }

    /// "2d 4h" for more than a day, otherwise "1:05:09" or "12:40".
    static func format(seconds: Int) -> String {
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        let secs = seconds % 60

        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.m) {
        CountdownText(target: .now.addingTimeInterval(12 * 60 + 40), prefix: "Next scan in")
            .textStyle(.headline)
        CountdownText(target: .now.addingTimeInterval(3 * 86_400 + 5 * 3_600))
            .textStyle(.scoreSmall)
        CountdownText(target: .now.addingTimeInterval(-10))
            .textStyle(.callout)
    }
    .foregroundStyle(.foam)
    .padding(Spacing.screen)
    .screenBackground()
}
