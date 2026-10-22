import SwiftUI

/// The "analysing" state: the photo dims, nitro bubbles sink through it and the copy rotates.
/// Under Reduce Motion the bubbles are skipped and the copy cross-fades.
struct PintLoader<Photo: View>: View {
    @ViewBuilder let photo: Photo

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bubbles = Bubble.field(count: 46)
    @State private var start = Date.now

    private let messages = ["Letting it settle…", "Finding the G…", "Measuring the line…"]
    private let messageDuration: TimeInterval = 1.8

    var body: some View {
        photo
            .overlay {
                ZStack {
                    Color.stout.opacity(0.6)

                    if !reduceMotion {
                        BubbleField(bubbles: bubbles)
                    }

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
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, Spacing.xl)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Analysing your pint")
    }
}

nonisolated private struct Bubble {
    var x: Double
    var speed: Double
    var radius: Double
    var phase: Double
    var wobble: Double
    var opacity: Double

    static func field(count: Int) -> [Bubble] {
        (0..<count).map { _ in
            Bubble(
                x: .random(in: 0.04...0.96),
                speed: .random(in: 0.05...0.14),
                radius: .random(in: 1.0...3.4),
                phase: .random(in: 0...1),
                wobble: .random(in: 0.6...1.8),
                opacity: .random(in: 0.25...0.6)
            )
        }
    }
}

/// Bubbles drift downward, as they do in a nitro stout. Drawn in one Canvas pass per frame.
private struct BubbleField: View {
    let bubbles: [Bubble]

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                for b in bubbles {
                    let progress = (t * b.speed + b.phase).truncatingRemainder(dividingBy: 1)
                    let y = progress * (size.height + 20) - 10
                    let x = (b.x + sin(t * b.wobble + b.phase * 2 * .pi) * 0.008) * size.width
                    let fade = sin(progress * .pi)
                    let rect = CGRect(x: x - b.radius, y: y - b.radius, width: b.radius * 2, height: b.radius * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(Color.foam.opacity(b.opacity * fade)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    PintLoader {
        SamplePintImage()
    }
    .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
    .padding(Spacing.screen)
    .screenBackground()
}
