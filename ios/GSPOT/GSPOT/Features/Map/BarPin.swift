import SwiftUI

/// A bar on the map: a little tulip pint (cream head on dark stout) in a round badge.
/// Bars confirmed to serve stout get a solid foam ring; unconfirmed ones a quieter dashed one.
/// Pops in when it first appears and grows a little when selected.
struct BarPin: View {
    let name: String
    let status: BarStatus
    let isSelected: Bool
    /// The pour rating badge, shown once a bar has enough ratings (`Bar.badgeRating`).
    var rating: Double?
    /// The bar's crown, when you (gold) or a crew mate (their colour) holds it.
    var crown: CrownPin?
    /// Your suggestion, still being checked (feedback round 6): dashed, with a clock.
    var isPending = false
    /// One of your favourites (phase 11): a small ruby heart, bottom left.
    var isFavorite = false
    /// You rated the pour here (phase 11): a small gold star, bottom right (the pending clock wins that corner).
    var isRated = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false
    /// Grows with Dynamic Type, but capped so the pin stays pin-sized on the map.
    @ScaledMetric(relativeTo: .caption2) private var ratingFontSize: CGFloat = 10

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
                    .frame(width: 14, height: 14 / TulipGlass.aspectRatio)
            }
            .frame(width: 34, height: 34)
            .overlay(alignment: .topLeading) {
                if let crown {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.stout)
                        .frame(width: 18, height: 18)
                        .background(crown.isMe ? Color.gold : crown.avatarColor.color, in: Circle())
                        .overlay { Circle().strokeBorder(Color.stout, lineWidth: 1) }
                        .offset(x: -8, y: -7)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if isFavorite {
                    cornerBadge("heart.fill", tint: .foam, background: .ruby)
                        .offset(x: -6, y: 4)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isRated && !isPending {
                    cornerBadge("star.fill", tint: .stout, background: .gold)
                        .offset(x: 6, y: 4)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isPending {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.stout)
                        .frame(width: 16, height: 16)
                        .background(Color.gold, in: Circle())
                        .overlay { Circle().strokeBorder(Color.stout, lineWidth: 1) }
                        .offset(x: 6, y: 4)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let rating {
                    Text(rating, format: .number.precision(.fractionLength(1)))
                        .font(.system(size: min(ratingFontSize, 14), weight: .bold, design: .rounded).monospacedDigit())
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
        var text = "\(name), \(isPending ? "your suggestion, waiting for a check by the Splitsy team" : isConfirmed ? "serves stout" : "not confirmed yet")"
        if let rating { text += ", pour rating \(rating.formatted(.number.precision(.fractionLength(1))))" }
        if let crown { text += crown.isMe ? ", you hold the crown" : ", a crew mate holds the crown" }
        if isFavorite { text += ", one of your favourites" }
        if isRated { text += ", you rated it" }
        return text
    }

    private func cornerBadge(_ systemName: String, tint: Color, background: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 16, height: 16)
            .background(background, in: Circle())
            .overlay { Circle().strokeBorder(Color.stout, lineWidth: 1) }
            .accessibilityHidden(true)
    }

    private var scale: CGFloat {
        if reduceMotion { return 1 }
        if !hasAppeared { return 0.4 }
        return isSelected ? 1.25 : 1
    }
}

/// Several bars close together when zoomed out: a round badge with the count. Tapping zooms in to them.
struct ClusterPin: View {
    let count: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 38
    @State private var hasAppeared = false

    var body: some View {
        Text(count, format: .number)
            .font(.system(.subheadline, design: .rounded, weight: .bold).monospacedDigit())
            .foregroundStyle(.stout)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: size, height: size)
            .background(.foam, in: Circle())
            .overlay { Circle().strokeBorder(Color.stout, lineWidth: 2) }
            .background { Circle().fill(Color.foam.opacity(0.25)).padding(-5) }
            .scaleEffect(reduceMotion || hasAppeared ? 1 : 0.4)
            .opacity(hasAppeared ? 1 : 0)
            .frame(minWidth: Spacing.minTouchTarget, minHeight: Spacing.minTouchTarget)
            .contentShape(Circle())
            .onAppear {
                withAnimation(Motion.respecting(reduceMotion, Motion.quick)) { hasAppeared = true }
            }
            .accessibilityElement()
            .accessibilityLabel("\(count) bars")
            .accessibilityHint("Double-tap to zoom in")
            .accessibilityAddTraits(.isButton)
    }
}

/// A tiny tulip pint: cream head on top, dark stout below, outlined. No letters or logo.
private struct PintGlyph: View {
    let tint: Color
    /// The head's share of the glass height; generous, so it still reads at pin size.
    private let head: CGFloat = 0.22

    var body: some View {
        Canvas { context, size in
            let glass = TulipGlass().path(in: CGRect(origin: .zero, size: size).insetBy(dx: 0.6, dy: 0.6))
            var inside = context
            inside.clip(to: glass)
            inside.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.stout))
            inside.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: size.height * head)), with: .color(tint))
            context.stroke(glass, with: .color(tint), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
        }
        .accessibilityHidden(true)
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
        ClusterPin(count: 7)
    }
    .padding(Spacing.xl)
    .screenBackground()
}
