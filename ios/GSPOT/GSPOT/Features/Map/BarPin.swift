import SwiftUI

/// A bar on the map. Confirmed bars are filled foam; unconfirmed ones are a quieter outline.
/// Pops in when it first appears and grows a little when selected.
struct BarPin: View {
    let name: String
    let status: BarStatus
    let isSelected: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    private var isConfirmed: Bool { status == .confirmed }

    var body: some View {
        VStack(spacing: -3) {
            ZStack {
                Circle()
                    .fill(isConfirmed ? Color.foam : Color.surfaceRaised)
                Circle()
                    .strokeBorder(
                        isConfirmed ? Color.stout.opacity(0.25) : Color.foamMuted,
                        style: StrokeStyle(lineWidth: 1.5, dash: isConfirmed ? [] : [3, 2.5])
                    )
                Image(systemName: "mug.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isConfirmed ? Color.stout : Color.foamMuted)
            }
            .frame(width: 32, height: 32)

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
        .accessibilityLabel("\(name), \(isConfirmed ? "confirmed" : "not confirmed yet")")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var scale: CGFloat {
        if reduceMotion { return 1 }
        if !hasAppeared { return 0.4 }
        return isSelected ? 1.25 : 1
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
        BarPin(name: "The Tara", status: .confirmed, isSelected: false)
        BarPin(name: "The Tara", status: .confirmed, isSelected: true)
        BarPin(name: "The Tara", status: .unconfirmed, isSelected: false)
        BarPin(name: "The Tara", status: .unconfirmed, isSelected: true)
    }
    .padding(Spacing.xl)
    .screenBackground()
}
