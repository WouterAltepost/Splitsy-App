import SwiftUI

/// Two swipeable pages that explain the game, then "Get started".
struct WelcomeView: View {
    let onStart: () -> Void
    /// "I already have an account": straight to log in.
    var onLogIn: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    private let pageCount = 2

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                WelcomeSplitPage(isActive: page == 0).tag(0)
                WelcomeCrewPage(isActive: page == 1).tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: Spacing.l) {
                PageDots(count: pageCount, current: page)
                PrimaryButton(page == pageCount - 1 ? "Get started" : "Next") {
                    if page < pageCount - 1 {
                        withAnimation(Motion.respecting(reduceMotion, Motion.standard)) { page += 1 }
                    } else {
                        onStart()
                    }
                }
                .contentTransition(.opacity)
                .animation(Motion.quick, value: page)
                if let onLogIn {
                    Button("I already have an account", action: onLogIn)
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .padding(.top, -Spacing.s)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.m)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: Pages

/// Page 1: the head settles onto the gold line, which is the whole game in one picture.
private struct WelcomeSplitPage: View {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var boundary: CGFloat = 0.06
    @State private var showsText = false

    var body: some View {
        WelcomePage(
            title: "Split the G with your crew",
            message: "After the first sip, the line between stout and head should sit right in the middle of the G. Snap your pint and Splitsy scores how close you got.",
            showsText: showsText
        ) {
            PintMark(boundary: boundary)
                .frame(width: 150)
        }
        .onAppear(perform: play)
        .onChange(of: isActive) { _, active in if active { play() } }
    }

    private func play() {
        guard !reduceMotion else {
            boundary = PintMark.target
            withAnimation(Motion.fade) { showsText = true }
            return
        }
        boundary = 0.06
        withAnimation(.smooth(duration: 1.6).delay(0.2)) { boundary = PintMark.target }
        withAnimation(Motion.standard.delay(0.1)) { showsText = true }
    }
}

/// Page 2: crews compete on the quality of their splits, in rounds with a prize.
private struct WelcomeCrewPage: View {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var rankWidth: CGFloat = 20
    @State private var visibleRows = 0

    private let rows: [(name: String, color: AvatarColor, score: Int, tier: Tier)] = [
        ("Sam de Vries", .teal, 100, .perfect),
        ("Noor Bakker", .violet, 91, .excellent),
        ("Daan Smit", .clay, 77, .good),
    ]

    var body: some View {
        WelcomePage(
            title: "Crews, not crowds",
            message: "Start a private crew, pick a prize, and see who splits it best each round. House rule: one scan per pint.",
            showsText: visibleRows > 0
        ) {
            Card {
                VStack(spacing: Spacing.s) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        HStack(spacing: Spacing.s) {
                            Text("\(index + 1)")
                                .textStyle(.scoreSmall)
                                .foregroundStyle(index == 0 ? .gold : .foamMuted)
                                .frame(minWidth: rankWidth)
                            Avatar(name: row.name, color: row.color, size: .s, showsWinnerRing: index == 0)
                            Text(row.name)
                                .textStyle(.headline)
                                .foregroundStyle(.foam)
                                .lineLimit(2)
                            Spacer(minLength: Spacing.xs)
                            ScoreBadge(score: row.score, tier: row.tier)
                        }
                        .opacity(index < visibleRows ? 1 : 0)
                        .offset(y: index < visibleRows || reduceMotion ? 0 : 12)
                    }
                }
            }
            .frame(maxWidth: 340)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("An example crew leaderboard")
        }
        .onAppear(perform: play)
        .onChange(of: isActive) { _, active in if active { play() } }
    }

    private func play() {
        guard isActive else { return }
        visibleRows = 0
        for index in rows.indices {
            withAnimation(Motion.respecting(reduceMotion, Motion.playful).delay(0.12 * Double(index) + 0.1)) {
                visibleRows = index + 1
            }
        }
    }
}

private struct WelcomePage<Hero: View>: View {
    let title: String
    let message: String
    let showsText: Bool
    @ViewBuilder let hero: Hero

    var body: some View {
        // Scrolls once large text no longer fits; centred while it does.
        ScrollView {
            content
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private var content: some View {
        VStack(spacing: Spacing.xl) {
            hero
            VStack(spacing: Spacing.s) {
                Text(title)
                    .textStyle(.display)
                    .foregroundStyle(.foam)
                Text(message)
                    .textStyle(.body)
                    .foregroundStyle(.foamMuted)
            }
            .multilineTextAlignment(.center)
            .opacity(showsText ? 1 : 0)
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.l)
        .frame(maxWidth: .infinity)
    }
}

private struct PageDots: View {
    let count: Int
    let current: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Color.foam : Color.foamFaint)
                    .frame(width: index == current ? 20 : 8, height: 8)
            }
        }
        .animation(Motion.respecting(reduceMotion, Motion.quick), value: current)
        .accessibilityElement()
        .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}

#Preview {
    NavigationStack {
        WelcomeView {}
    }
    .preferredColorScheme(.dark)
}
