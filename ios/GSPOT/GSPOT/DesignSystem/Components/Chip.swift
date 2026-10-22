import SwiftUI

/// A selectable or tappable pill: filters, the bar chip on the scanner.
/// Use `.glass` only when the chip floats over the map or camera.
struct Chip: View {
    enum Style { case solid, glass }

    let title: String
    var systemImage: String?
    var isSelected = false
    var style: Style = .solid
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, isSelected: Bool = false, style: Style = .solid, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.style = style
        self.action = action
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.xs) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .symbolRenderingMode(.hierarchical)
                }
                Text(title)
                    .lineLimit(1)
            }
            .textStyle(.callout)
            .foregroundStyle(isSelected ? Color.stout : Color.foam)
            .padding(.horizontal, Spacing.s)
            .frame(minHeight: Spacing.minTouchTarget - 8)
            .background {
                switch style {
                case .solid:
                    shape.fill(isSelected ? Color.foam : Color.surfaceRaised)
                        .overlay { shape.strokeBorder(.hairline, lineWidth: 1) }
                case .glass:
                    if isSelected {
                        shape.fill(.foam)
                    }
                }
            }
            .modifier(GlassIfNeeded(isGlass: style == .glass && !isSelected, shape: shape))
            .contentShape(shape)
            .frame(minHeight: Spacing.minTouchTarget)
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct GlassIfNeeded: ViewModifier {
    let isGlass: Bool
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        if isGlass {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
        }
    }
}

#Preview {
    @Previewable @State var selected = "All"

    VStack(alignment: .leading, spacing: Spacing.m) {
        HStack {
            ForEach(["All", "Confirmed", "Unconfirmed"], id: \.self) { filter in
                Chip(filter, isSelected: selected == filter) { selected = filter }
            }
        }
        Chip("At: The Dubliner", systemImage: "mappin.and.ellipse", style: .glass) {}
    }
    .padding(Spacing.screen)
    .screenBackground()
}
