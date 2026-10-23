import SwiftUI

/// Raw measurements from `score-scan`, normalized 0...1 from the top of the photo.
nonisolated struct OverlayMeasurements: Equatable, Sendable {
    var gTopY: Double?
    var gBottomY: Double?
    var glassRimY: Double?
    var glassBaseY: Double?
    var boundaryY: Double?
}

/// Draws the target split line (gold, dashed) and the measured line (cream) on top of a photo.
/// Place it in an `.overlay` on the photo so both share the same frame.
/// Animate `targetProgress` and `measuredProgress` from 0 to 1 to draw the lines left to right.
struct ScanPhotoOverlay: View {
    let targetY: Double
    let measuredY: Double
    var targetProgress: CGFloat = 1
    var measuredProgress: CGFloat = 1
    /// When set, draws and labels every measurement (DEBUG "Show measurements").
    var debugMeasurements: OverlayMeasurements?
    /// Fraction of the width left empty on each side of the lines.
    var horizontalInset: CGFloat = 0.14

    var body: some View {
        ZStack {
            if let debugMeasurements {
                DebugMarks(marks: debugMarks(for: debugMeasurements))
            }

            HorizontalLine(y: targetY, inset: horizontalInset)
                .trim(from: 0, to: targetProgress)
                .stroke(.gold, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [10, 8]))
                .shadow(color: .black.opacity(0.6), radius: 2)

            HorizontalLine(y: measuredY, inset: horizontalInset)
                .trim(from: 0, to: measuredProgress)
                .stroke(.foam, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .shadow(color: .black.opacity(0.6), radius: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func debugMarks(for m: OverlayMeasurements) -> [DebugMark] {
        let marks: [(String, Double?, Color)] = [
            ("rim", m.glassRimY, .foamMuted),
            ("G top", m.gTopY, .goldGlow),
            ("target", targetY, .gold),
            ("line", m.boundaryY, .foam),
            ("G bottom", m.gBottomY, .goldGlow),
            ("base", m.glassBaseY, .foamMuted),
        ]
        // Lines near each other (line, G top, target, G bottom) would stack their labels,
        // so labels alternate sides from top to bottom.
        return marks
            .compactMap { label, y, color in y.map { (label, $0, color) } }
            .sorted { $0.1 < $1.1 }
            .enumerated()
            .map { index, mark in
                DebugMark(label: mark.0, y: mark.1, color: mark.2, side: index.isMultiple(of: 2) ? .trailing : .leading)
            }
    }
}

nonisolated private struct HorizontalLine: Shape {
    var y: Double
    var inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let lineY = rect.minY + rect.height * y
        return Path { p in
            p.move(to: CGPoint(x: rect.minX + rect.width * inset, y: lineY))
            p.addLine(to: CGPoint(x: rect.maxX - rect.width * inset, y: lineY))
        }
    }
}

private struct DebugMark: Identifiable {
    let label: String
    let y: Double
    let color: Color
    let side: HorizontalAlignment
    var id: String { label }
}

private struct DebugMarks: View {
    let marks: [DebugMark]

    var body: some View {
        GeometryReader { proxy in
            ForEach(marks) { mark in
                let y = proxy.size.height * mark.y

                Path { p in
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: proxy.size.width, y: y))
                }
                .stroke(mark.color.opacity(0.9), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                Text("\(mark.label) \(mark.y, format: .number.precision(.fractionLength(3)))")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(mark.color)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.stout.opacity(0.75), in: Capsule())
                    .frame(maxWidth: .infinity, alignment: Alignment(horizontal: mark.side, vertical: .center))
                    .padding(.horizontal, 4)
                    .position(x: proxy.size.width / 2, y: y - 9)
            }
        }
    }
}

#Preview("Result") {
    SamplePintImage()
        .overlay {
            ScanPhotoOverlay(targetY: SamplePintImage.targetY, measuredY: SamplePintImage.measurements.boundaryY ?? 0)
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
        .padding(Spacing.screen)
        .screenBackground()
}

#Preview("Debug measurements") {
    SamplePintImage()
        .overlay {
            ScanPhotoOverlay(
                targetY: SamplePintImage.targetY,
                measuredY: SamplePintImage.measurements.boundaryY ?? 0,
                debugMeasurements: SamplePintImage.measurements
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
        .padding(Spacing.screen)
        .screenBackground()
}
