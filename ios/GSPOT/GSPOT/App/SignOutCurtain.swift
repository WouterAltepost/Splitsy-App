import SwiftUI

/// Plays over the whole app while signing out: the screen fills like a pint (a tan surge rising under its cream
/// head, which runs off the top), the stout settles dark, and "Cheers" appears. `SessionModel` signs out once
/// the screen is covered, so the log in screen is ready underneath when the curtain fades away.
/// Reduce Motion: a plain fade to stout with the same words.
struct SignOutCurtain: View {
    /// How long the stout takes to cover the screen. `SessionModel.signOut` waits this long before signing out.
    static let riseDuration: Duration = .milliseconds(800)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var level: CGFloat = 0
    @State private var isSettled = false
    @State private var showsText = false

    private static let headHeight: CGFloat = 90

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let head = Self.headHeight
            ZStack {
                if reduceMotion {
                    Color.stout
                } else {
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [PintColor.headTop, PintColor.head, PintColor.headShade, PintColor.headCollar],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: head)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 40, topTrailingRadius: 40, style: .continuous))
                        LinearGradient(
                            colors: [PintColor.surgeLight, PintColor.surgeDark, PintColor.rubyDeep, PintColor.stout],
                            startPoint: .top, endPoint: .bottom
                        )
                        .overlay { Color.stout.opacity(isSettled ? 1 : 0) }
                        .frame(height: height + 40)
                    }
                    .offset(y: height - level * (height + head))
                }

                VStack(spacing: Spacing.s) {
                    Text("Cheers.")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("You're signed out. See you next round.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.screen)
                .opacity(showsText ? 1 : 0)
                .scaleEffect(showsText || reduceMotion ? 1 : 0.96)
            }
            .frame(width: proxy.size.width, height: height)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
        .sensoryFeedback(.impact(weight: .light), trigger: isSettled) { _, settled in settled }
        .task { await play() }
    }

    private func play() async {
        if reduceMotion {
            withAnimation(Motion.fade) { showsText = true }
            return
        }
        withAnimation(.easeInOut(duration: 0.8)) { level = 1 }
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(.easeInOut(duration: 0.6)) { isSettled = true }
        try? await Task.sleep(for: .milliseconds(350))
        withAnimation(Motion.standard) { showsText = true }
    }
}

#Preview {
    ZStack {
        Color.blue.ignoresSafeArea()
        SignOutCurtain()
    }
}
