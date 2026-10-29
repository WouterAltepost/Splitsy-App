import SwiftUI

/// Six boxes over one invisible text field. Long-press pastes work.
/// `.digits` gets the `.oneTimeCode` content type, so iOS offers the code from Mail or Messages above the keyboard.
/// `.inviteCode` takes letters and digits; the binding's setter should sanitize (`Validation.sanitizedInviteInput`).
struct OneTimeCodeField: View {
    enum Kind {
        case digits, inviteCode
    }

    @Binding var code: String
    var kind: Kind = .digits
    var length = 6
    var isError = false
    /// Increment to shake the boxes (replaced by nothing under Reduce Motion; the error color still shows).
    var shakeTrigger = 0
    var isFocused: FocusState<Bool>.Binding

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shakes = !reduceMotion
        return HStack(spacing: Spacing.xs) {
            ForEach(0..<length, id: \.self) { index in
                box(at: index)
            }
        }
        .keyframeAnimator(initialValue: 0.0, trigger: shakeTrigger) { content, offset in
            content.offset(x: shakes ? offset : 0)
        } keyframes: { _ in
            KeyframeTrack {
                LinearKeyframe(-10, duration: 0.06)
                LinearKeyframe(10, duration: 0.08)
                LinearKeyframe(-6, duration: 0.08)
                LinearKeyframe(6, duration: 0.08)
                LinearKeyframe(0, duration: 0.06)
            }
        }
        .overlay {
            TextField("", text: $code)
                .keyboardType(kind == .digits ? .numberPad : .asciiCapable)
                .textContentType(kind == .digits ? .oneTimeCode : nil)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused(isFocused)
                .foregroundStyle(.clear)
                .tint(.clear)
                .accessibilityLabel(kind == .digits ? "Verification code" : "Invite code")
                .accessibilityValue(code.isEmpty ? "Empty" : code.map(String.init).joined(separator: " "))
        }
        .contentShape(Rectangle())
        .onTapGesture { isFocused.wrappedValue = true }
    }

    private func box(at index: Int) -> some View {
        let characters = Array(code)
        let digit = index < characters.count ? String(characters[index]) : ""
        let isCurrent = isFocused.wrappedValue && index == min(characters.count, length - 1)

        return Text(digit)
            .font(.system(.title, design: .rounded, weight: .semibold).monospacedDigit())
            .foregroundStyle(.foam)
            .contentTransition(reduceMotion ? .opacity : .numericText())
            // Six boxes share one row, so the digits stop growing at accessibility2; the box grows with them.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(maxWidth: 52)
            .frame(minHeight: 60)
            .frame(maxWidth: .infinity)
            .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                    .strokeBorder(borderColor(isCurrent: isCurrent), lineWidth: isCurrent || isError ? 1.5 : 1)
            }
            .animation(Motion.quick, value: digit)
            .animation(Motion.quick, value: isCurrent)
            .accessibilityHidden(true)
    }

    private func borderColor(isCurrent: Bool) -> Color {
        if isError { return Color.ruby.opacity(0.8) }
        return isCurrent ? .foam : .hairline
    }
}

#Preview {
    @Previewable @State var code = "1234"
    @Previewable @FocusState var focused: Bool
    VStack(spacing: Spacing.l) {
        OneTimeCodeField(code: $code, isFocused: $focused)
        OneTimeCodeField(code: .constant("987654"), isError: true, isFocused: $focused)
        OneTimeCodeField(code: .constant("XK7P"), kind: .inviteCode, isFocused: $focused)
    }
    .padding(Spacing.screen)
    .screenBackground()
}
