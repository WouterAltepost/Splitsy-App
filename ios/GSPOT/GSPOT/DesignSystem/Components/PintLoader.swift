import SwiftUI

/// The "analysing" state on the photo: it dims around the pint, green corner brackets snap onto the glass,
/// and a green scan line sweeps up and down between them. The rotating copy is `PintLoaderCaption`,
/// placed below the photo so it never covers the pint.
/// Under Reduce Motion the brackets fade in and the line pulses in place instead of sweeping.
struct PintLoader<Photo: View>: View {
    /// Where the glass is, normalized 0...1 from the top left. See `PintLocator`.
    var pintBox: CGRect = PintLocator.fallback
    @ViewBuilder let photo: Photo

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        photo
            .overlay {
                GeometryReader { proxy in
                    ScanFrame(size: proxy.size, box: frame(in: proxy.size), reduceMotion: reduceMotion)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Analysing your pint")
    }

    /// Fixed room between the glass and the brackets, on top of `PintLocator`'s proportional padding.
    private let outset = CGSize(width: 22, height: 26)

    /// The box in points, grown by `outset` and kept inside the photo.
    private func frame(in size: CGSize) -> CGRect {
        let box = CGRect(
            x: pintBox.minX * size.width,
            y: pintBox.minY * size.height,
            width: pintBox.width * size.width,
            height: pintBox.height * size.height
        )
        let inner = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
        return box.insetBy(dx: -outset.width, dy: -outset.height).intersection(inner)
    }
}

/// "Letting it settle…", "Finding the G…", "Measuring the line…", rotating under the photo while it's analysed.
struct PintLoaderCaption: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    private let messages = ["Letting it settle…", "Finding the G…", "Measuring the line…"]
    private let messageDuration: TimeInterval = 1.8

    var body: some View {
        TimelineView(.periodic(from: start, by: messageDuration)) { context in
            let index = max(0, Int(context.date.timeIntervalSince(start) / messageDuration)) % messages.count
            ZStack {
                Text(messages[index])
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                    .id(index)
                    .transition(Motion.transition(reduceMotion, .push(from: .bottom)))
            }
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: index)
            .frame(maxWidth: .infinity)
            .clipped()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Analysing your pint")
    }
}

/// Dims everything outside `box`, snaps the corner brackets on, then runs the scan line.
private struct ScanFrame: View {
    let size: CGSize
    let box: CGRect
    let reduceMotion: Bool

    @State private var bracketsIn = false
    @State private var isSweepingDown = false
    @State private var isLineVisible = false

    private let cornerRadius: CGFloat = 22
    /// The line stays this far inside the brackets at the ends of its sweep.
    private let lineInset: CGFloat = 14

    var body: some View {
        ZStack {
            // Dark outside the glass, untouched inside.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addRoundedRect(in: box, cornerSize: CGSize(width: cornerRadius, height: cornerRadius), style: .continuous)
            }
            .fill(Color.stout.opacity(0.55), style: FillStyle(eoFill: true))

            CornerBrackets(cornerRadius: cornerRadius)
                .stroke(Color.scanFrame, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .shadow(color: Color.scanFrame.opacity(0.6), radius: 6)
                .frame(width: box.width, height: box.height)
                .scaleEffect(bracketsIn || reduceMotion ? 1 : 1.12)
                .opacity(bracketsIn ? 1 : 0)
                .position(x: box.midX, y: box.midY)

            scanLine
                .frame(width: max(0, box.width - lineInset * 2))
                .position(x: box.midX, y: lineY)
                .opacity(isLineVisible ? 1 : 0)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .onAppear(perform: animate)
    }

    /// A crisp line with a soft glow on both sides.
    private var scanLine: some View {
        ZStack {
            LinearGradient(
                colors: [Color.scanLine.opacity(0), Color.scanLine.opacity(0.28), Color.scanLine.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 48)
            Capsule()
                .fill(Color.scanLine)
                .frame(height: 3)
                .shadow(color: Color.scanLine.opacity(0.9), radius: 5)
        }
    }

    private var lineY: CGFloat {
        if reduceMotion { return box.midY }
        return isSweepingDown ? box.maxY - lineInset : box.minY + lineInset
    }

    private func animate() {
        if reduceMotion {
            withAnimation(Motion.fade) { bracketsIn = true }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { isLineVisible = true }
            return
        }
        withAnimation(Motion.quick) { bracketsIn = true }
        withAnimation(Motion.fade.delay(0.35)) { isLineVisible = true }
        withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true).delay(0.35)) { isSweepingDown = true }
    }
}

/// Only the four corners of a rounded rectangle, like a camera's focus frame.
private struct CornerBrackets: Shape {
    var cornerRadius: CGFloat
    /// How far each arm runs from the corner, as a share of the shorter side.
    var armFraction: CGFloat = 0.18

    nonisolated func path(in rect: CGRect) -> Path {
        let arm = min(rect.width, rect.height) * armFraction
        let r = min(cornerRadius, arm)
        return Path { p in
            // Top left
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
            p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))
            // Top right
            p.move(to: CGPoint(x: rect.maxX - arm, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + arm))
            // Bottom right
            p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))
            // Bottom left
            p.move(to: CGPoint(x: rect.minX + arm, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
            p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - arm))
        }
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        PintLoader(pintBox: SamplePintImage.glassBox) {
            SamplePintImage()
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
        PintLoaderCaption()
    }
    .padding(Spacing.screen)
    .screenBackground()
}
