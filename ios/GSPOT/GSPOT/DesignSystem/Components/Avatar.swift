import SwiftUI

/// A circle with initials on one of the 8 preset colors. Winners get a gold ring.
struct Avatar: View {
    enum Size: CGFloat, CaseIterable {
        case xs = 24
        case s = 32
        case m = 44
        case l = 72
    }

    let name: String
    let color: AvatarColor
    var size: Size = .m
    var showsWinnerRing = false

    var body: some View {
        Circle()
            .fill(color.color)
            .overlay {
                Text(Self.initials(from: name))
                    .font(.system(size: size.rawValue * 0.4, weight: .semibold, design: .rounded))
                    .foregroundStyle(.stout)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: size.rawValue, height: size.rawValue)
            .padding(showsWinnerRing ? ringWidth + 2 : 0)
            .overlay {
                if showsWinnerRing {
                    Circle().strokeBorder(.gold, lineWidth: ringWidth)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(showsWinnerRing ? "\(name), winner" : name)
    }

    private var ringWidth: CGFloat { max(2, size.rawValue / 18) }

    static func initials(from name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        let letters = words.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

#Preview {
    HStack(spacing: Spacing.m) {
        ForEach(Avatar.Size.allCases, id: \.self) { size in
            Avatar(name: "Wouter Altepost", color: .clay, size: size)
        }
        Avatar(name: "Sam", color: .gold, size: .l, showsWinnerRing: true)
    }
    .padding(Spacing.screen)
    .screenBackground()
}
