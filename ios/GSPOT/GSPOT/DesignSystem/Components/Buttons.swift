import SwiftUI

/// Full-width filled button: 52 pt high, radius 16, scales to 0.97 with a light haptic on press.
struct FilledButtonStyle: ButtonStyle {
    let fill: Color
    let foreground: Color

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(.headline)
            .foregroundStyle(isEnabled ? foreground : .foamFaint)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, Spacing.m)
            .background(
                isEnabled ? fill : Color.surfaceRaised,
                in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
            .sensoryFeedback(Haptics.buttonPress, trigger: configuration.isPressed) { _, isPressed in isPressed }
    }
}

/// The main call to action: foam fill, stout text.
struct PrimaryButton: View {
    let title: String
    var systemImage: String?
    var isLoading = false
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            LoadingLabel(title: title, systemImage: systemImage, isLoading: isLoading, tint: .stout)
        }
        .buttonStyle(FilledButtonStyle(fill: .foam, foreground: .stout))
        .allowsHitTesting(!isLoading)
    }
}

/// Secondary actions: raised surface fill, foam text.
struct SecondaryButton: View {
    let title: String
    var systemImage: String?
    var isLoading = false
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            LoadingLabel(title: title, systemImage: systemImage, isLoading: isLoading, tint: .foam)
        }
        .buttonStyle(FilledButtonStyle(fill: .surfaceRaised, foreground: .foam))
        .allowsHitTesting(!isLoading)
    }
}

/// Destructive actions. `.text` for inline use, `.filled` for the final confirmation.
struct DestructiveButton: View {
    enum Style { case text, filled }

    let title: String
    var style: Style = .text
    var isLoading = false
    let action: () -> Void

    init(_ title: String, style: Style = .text, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.style = style
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        switch style {
        case .text:
            Button(title, role: .destructive, action: action)
                .textStyle(.headline)
                .foregroundStyle(.ruby)
                .frame(minHeight: Spacing.minTouchTarget)
        case .filled:
            Button(role: .destructive, action: action) {
                LoadingLabel(title: title, systemImage: nil, isLoading: isLoading, tint: .foam)
            }
            .buttonStyle(FilledButtonStyle(fill: .ruby, foreground: .foam))
            .allowsHitTesting(!isLoading)
        }
    }
}

/// Keeps the button's size stable while a spinner replaces the title.
private struct LoadingLabel: View {
    let title: String
    let systemImage: String?
    let isLoading: Bool
    let tint: Color

    var body: some View {
        ZStack {
            Group {
                if let systemImage {
                    Label(title, systemImage: systemImage)
                } else {
                    Text(title)
                }
            }
            .opacity(isLoading ? 0 : 1)

            if isLoading {
                ProgressView().tint(tint)
            }
        }
        .accessibilityLabel(isLoading ? "\(title), loading" : title)
    }
}

#Preview {
    VStack(spacing: Spacing.m) {
        PrimaryButton("Split the G", systemImage: "camera.fill") {}
        PrimaryButton("Uploading", isLoading: true) {}
        PrimaryButton("Disabled") {}.disabled(true)
        SecondaryButton("Join with code") {}
        DestructiveButton("Leave crew") {}
        DestructiveButton("Delete account", style: .filled) {}
    }
    .padding(Spacing.screen)
    .screenBackground()
}
