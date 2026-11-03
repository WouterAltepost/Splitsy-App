import SwiftUI

/// What `Avatar` and `AvatarStack` need to draw one person.
struct AvatarItem: Identifiable, Hashable {
    let id: String
    let name: String
    let color: AvatarColor
    var photoPath: String? = nil
}

/// Overlapping avatars with a "+3" overflow bubble.
struct AvatarStack: View {
    let people: [AvatarItem]
    var size: Avatar.Size = .s
    var maxVisible = 4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: -size.rawValue * 0.3) {
            ForEach(visible) { person in
                Avatar(name: person.name, color: person.color, photoPath: person.photoPath, size: size)
                    .overlay { Circle().stroke(.stout, lineWidth: 2) }
                    // Slides in or out when the list changes inside an animation (RSVP); a plain fade otherwise.
                    .transition(Motion.transition(reduceMotion, .scale(scale: 0.5).combined(with: .opacity)))
            }
            if overflow > 0 {
                Circle()
                    .fill(.surfaceRaised)
                    .overlay {
                        Text("+\(overflow)")
                            .font(.system(size: size.rawValue * 0.36, weight: .semibold, design: .rounded))
                            .foregroundStyle(.foam)
                            .monospacedDigit()
                    }
                    .overlay { Circle().stroke(.stout, lineWidth: 2) }
                    .frame(width: size.rawValue, height: size.rawValue)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private var visible: ArraySlice<AvatarItem> { people.prefix(maxVisible) }
    private var overflow: Int { max(0, people.count - maxVisible) }

    private var accessibilityText: String {
        let names = visible.map(\.name).formatted(.list(type: .and))
        return overflow > 0 ? "\(names) and \(overflow) more" : names
    }
}

extension AvatarItem {
    static let samples: [AvatarItem] = [
        AvatarItem(id: "1", name: "Wouter Altepost", color: .clay),
        AvatarItem(id: "2", name: "Sam de Vries", color: .teal),
        AvatarItem(id: "3", name: "Noor Bakker", color: .violet),
        AvatarItem(id: "4", name: "Joris Jansen", color: .moss),
        AvatarItem(id: "5", name: "Eva Smit", color: .rose),
        AvatarItem(id: "6", name: "Daan Visser", color: .indigo),
        AvatarItem(id: "7", name: "Lotte Mulder", color: .gold),
    ]
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.m) {
        AvatarStack(people: Array(AvatarItem.samples.prefix(3)))
        AvatarStack(people: AvatarItem.samples)
        AvatarStack(people: AvatarItem.samples, size: .xs, maxVisible: 5)
    }
    .padding(Spacing.screen)
    .screenBackground()
}
