import SwiftUI

/// A bar on the map: a little pint (cream head on dark stout) in a round badge.
/// Confirmed bars get a solid foam ring; unconfirmed ones a quieter dashed one.
/// Pops in when it first appears and grows a little when selected.
struct BarPin: View {
    let name: String
    let status: BarStatus
    let isSelected: Bool
    /// The pour rating badge, shown once a bar has enough ratings (`Bar.badgeRating`).
    var rating: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    private var isConfirmed: Bool { status == .confirmed }

    var body: some View {
        VStack(spacing: -3) {
            ZStack {
                Circle()
                    .fill(isConfirmed ? Color.stout : Color.surfaceRaised)
                Circle()
                    .strokeBorder(
                        isConfirmed ? Color.foam : Color.foamMuted,
                        style: StrokeStyle(lineWidth: isConfirmed ? 2 : 1.5, dash: isConfirmed ? [] : [3, 2.5])
                    )
                PintGlyph(tint: isConfirmed ? .foam : .foamMuted)
                    .frame(width: 13, height: 18)
            }
            .frame(width: 32, height: 32)
            .overlay(alignment: .topTrailing) {
                if let rating {
                    Text(rating, format: .number.precision(.fractionLength(1)))
                        .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.stout)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.foam, in: Capsule())
                        .overlay { Capsule().strokeBorder(Color.stout, lineWidth: 1) }
                        .offset(x: 12, y: -6)
                        .accessibilityHidden(true)
                }
            }

            PinTail()
                .fill(isConfirmed ? Color.foam : Color.foamMuted)
                .frame(width: 10, height: 7)
        }
        .scaleEffect(scale, anchor: .bottom)
        .opacity(hasAppeared ? 1 : 0)
        .frame(minWidth: Spacing.minTouchTarget, minHeight: Spacing.minTouchTarget, alignment: .bottom)
        .contentShape(Rectangle())
        .animation(Motion.respecting(reduceMotion, Motion.quick), value: isSelected)
        .onAppear {
            withAnimation(Motion.respecting(reduceMotion, Motion.quick)) { hasAppeared = true }
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityText: String {
        var text = "\(name), \(isConfirmed ? "confirmed" : "not confirmed yet")"
        if let rating { text += ", pour rating \(rating.formatted(.number.precision(.fractionLength(1))))" }
        return text
    }

    private var scale: CGFloat {
        if reduceMotion { return 1 }
        if !hasAppeared { return 0.4 }
        return isSelected ? 1.25 : 1
    }
}

/// A tiny pint: tapered glass, cream head on top, dark stout below. No letters or logo.
private struct PintGlyph: View {
    let tint: Color

    var body: some View {
        ZStack {
            PintSection(from: 0.3, to: 1).fill(Color.stout)
            PintSection(from: 0, to: 0.3).fill(tint)
            PintSection(from: 0, to: 1).stroke(tint, style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The slice of a pint glass between two heights (0 = rim, 1 = base).
nonisolated private struct PintSection: Shape {
    let from: CGFloat
    let to: CGFloat

    func path(in rect: CGRect) -> Path {
        let topHalf = rect.width / 2
        let baseHalf = rect.width * 0.34
        func halfWidth(at t: CGFloat) -> CGFloat { topHalf + (baseHalf - topHalf) * t }
        let yTop = rect.minY + rect.height * from
        let yBottom = rect.minY + rect.height * to
        return Path { p in
            p.move(to: CGPoint(x: rect.midX - halfWidth(at: from), y: yTop))
            p.addLine(to: CGPoint(x: rect.midX + halfWidth(at: from), y: yTop))
            p.addLine(to: CGPoint(x: rect.midX + halfWidth(at: to), y: yBottom))
            p.addLine(to: CGPoint(x: rect.midX - halfWidth(at: to), y: yBottom))
            p.closeSubpath()
        }
    }
}

/// The small point under the pin's circle.
nonisolated private struct PinTail: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

#Preview {
    HStack(spacing: Spacing.l) {
        BarPin(name: "The Tara", status: .confirmed, isSelected: false, rating: 8.6)
        BarPin(name: "The Tara", status: .confirmed, isSelected: true)
        BarPin(name: "The Tara", status: .unconfirmed, isSelected: false)
        BarPin(name: "The Tara", status: .unconfirmed, isSelected: true)
    }
    .padding(Spacing.xl)
    .screenBackground()
}
