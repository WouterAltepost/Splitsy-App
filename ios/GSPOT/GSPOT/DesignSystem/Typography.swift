import SwiftUI

/// Type styles from docs/DESIGN.md. Every style is tied to a Dynamic Type text style so it scales.
/// Apply with `.textStyle(.title)`; never set fonts ad hoc in views.
enum TextStyle {
    /// New York 34 bold. Big screen titles, celebration headlines.
    case display
    /// New York 22 semibold. Section and card titles.
    case title
    /// SF Pro 17 semibold. Row titles, buttons.
    case headline
    /// SF Pro 17 regular.
    case body
    /// SF Pro 15 regular. Secondary info.
    case callout
    /// SF Pro 12 medium, +0.3 tracking. Labels, badges, timestamps.
    case caption
    /// SF Pro Rounded 96 black, monospaced digits. The scan result score.
    case scoreHuge
    /// SF Pro Rounded 17 bold, monospaced digits. Badges, leaderboard numbers.
    case scoreSmall
}

extension View {
    func textStyle(_ style: TextStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }
}

private struct TextStyleModifier: ViewModifier {
    let style: TextStyle
    @ScaledMetric(relativeTo: .largeTitle) private var scoreHugeSize: CGFloat = 96

    func body(content: Content) -> some View {
        content
            .font(font)
            .tracking(style == .caption ? 0.3 : 0)
    }

    private var font: Font {
        switch style {
        case .display: .system(.largeTitle, design: .serif, weight: .bold)
        case .title: .system(.title2, design: .serif, weight: .semibold)
        case .headline: .headline
        case .body: .body
        case .callout: .subheadline
        case .caption: .system(.caption, weight: .medium)
        case .scoreHuge: .system(size: scoreHugeSize, weight: .black, design: .rounded).monospacedDigit()
        case .scoreSmall: .system(.body, design: .rounded, weight: .bold).monospacedDigit()
        }
    }
}
