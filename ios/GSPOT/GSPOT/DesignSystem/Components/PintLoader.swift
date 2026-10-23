import SwiftUI

/// The "analysing" state: the photo dims around the pint, a border draws itself around the glass,
/// and a scan line sweeps up and down inside it while the copy rotates.
/// Under Reduce Motion the border fades in and the line pulses in place instead of sweeping.
struct PintLoader<Photo: View>: View {
    /// Where the glass is, normalized 0...1 from the top left. See `PintLocator`.
    var pintBox: CGRect = PintLocator.fallback
    @ViewBuilder let photo: Photo

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    private let messages = ["Letting it settle…", "Finding the G…", "Measuring the line…"]
    private let messageDuration: TimeInterval = 1.8

    var body: some View {
        photo
            .overlay {
                ZStack {
                    GeometryReader { proxy in
                        ScanFrame(size: proxy.size, box: frame(in: proxy.size), reduceMotion: reduceMotion)
                    }

                    TimelineView(.periodic(from: start, by: messageDuration)) { context in
                        let index = max(0, Int(context.date.timeIntervalSince(start) / messageDuration)) % messages.count
                        ZStack {
                            Text(messages[index])
                                .textStyle(.title)
                                .foregroundStyle(.foam)
                                .shadow(color: .black.opacity(0.6), radius: 4)
                                .id(index)
                                .transition(Motion.transition(reduceMotion, .push(from: .bottom)))
                        }
                        .animation(Motion.respecting(reduceMotion, Motion.standard), value: index)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, Spacing.xl)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Analysing your pint")
    }

    private func frame(in size: CGSize) -> CGRect {
        CGRect(
            x: pintBox.minX * size.width,
            y: pintBox.minY * size.height,
            width: pintBox.width * size.width,
            height: pintBox.height * size.height
        )
    }
}

/// Dims everything outside `box`, draws the border, then runs the scan line.
private struct ScanFrame: View {
    let size: CGSize
    let box: CGRect
    let reduceMotion: Bool

    @State private var borderProgress: CGFloat = 0
    @State private var isSweepingDown = false
    @State private var isLineVisible = false

    private let cornerRadius: CGFloat = 20
    /// The line stays this far inside the border at the ends of its sweep.
    private let lineInset: CGFloat = 10

    var body: some View {
        ZStack {
            // Dark outside the glass, a lighter veil over it.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addRoundedRect(in: box, cornerSize: CGSize(width: cornerRadius, height: cornerRadius), style: .continuous)
            }
            .fill(Color.stout.opacity(0.62), style: FillStyle(eoFill: true))

            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.stout.opacity(0.18))
                .frame(width: box.width, height: box.height)
                .position(x: box.midX, y: box.midY)

            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .trim(from: 0, to: borderProgress)
                .stroke(Color.foam.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: box.width, height: box.height)
                .position(x: box.midX, y: box.midY)
                .shadow(color: Color.foam.opacity(0.35), radius: 6)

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
                colors: [Color.foam.opacity(0), Color.foam.opacity(0.22), Color.foam.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 44)
            Capsule()
                .fill(Color.foam)
                .frame(height: 2.5)
                .shadow(color: Color.foam.opacity(0.8), radius: 4)
        }
    }

    private var lineY: CGFloat {
        if reduceMotion { return box.midY }
        return isSweepingDown ? box.maxY - lineInset : box.minY + lineInset
    }

    private func animate() {
        if reduceMotion {
            withAnimation(Motion.fade) { borderProgress = 1 }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { isLineVisible = true }
            return
        }
        withAnimation(.easeInOut(duration: 0.6)) { borderProgress = 1 }
        withAnimation(Motion.fade.delay(0.5)) { isLineVisible = true }
        withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true).delay(0.5)) { isSweepingDown = true }
    }
}

#Preview {
    PintLoader(pintBox: SamplePintImage.glassBox) {
        SamplePintImage()
    }
    .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
    .padding(Spacing.screen)
    .screenBackground()
}
