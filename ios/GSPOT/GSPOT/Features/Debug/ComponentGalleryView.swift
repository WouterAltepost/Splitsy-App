#if DEBUG
import SwiftUI

/// Every design-system component in one scrollable page. DEBUG builds only.
struct ComponentGalleryView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedChip = "All"
    @State private var isLoading = false
    @State private var showsMeasurements = false
    @State private var targetProgress: CGFloat = 1
    @State private var measuredProgress: CGFloat = 1
    @State private var overlayOpacity: Double = 1
    @State private var countdownTarget = Date.now.addingTimeInterval(12 * 60 + 40)
    @State private var fieldText = ""
    @State private var code = "12"
    @FocusState private var isCodeFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                colors
                typography
                buttons
                cards
                forms
                avatars
                scores
                chips
                countdowns
                states
                overlay
                loader
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.l)
        }
        .screenBackground()
        .navigationTitle("Component Gallery")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Sections

    private var colors: some View {
        GallerySection("Colors") {
            let swatches: [(String, Color)] = [
                ("stout", .stout), ("surface", .surface), ("surfaceRaised", .surfaceRaised),
                ("foam", .foam), ("foamMuted", .foamMuted), ("foamFaint", .foamFaint),
                ("gold", .gold), ("goldGlow", .goldGlow), ("ruby", .ruby), ("moss", .moss),
            ]
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Spacing.s)], spacing: Spacing.s) {
                ForEach(swatches, id: \.0) { name, color in
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                            .fill(color)
                            .frame(height: 44)
                            .overlay {
                                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                                    .strokeBorder(.hairline, lineWidth: 1)
                            }
                        Text(name).textStyle(.caption).foregroundStyle(.foamMuted)
                    }
                }
            }
            HStack(spacing: Spacing.xs) {
                ForEach(AvatarColor.allCases, id: \.self) { preset in
                    Circle().fill(preset.color).frame(width: 28, height: 28)
                }
            }
        }
    }

    private var typography: some View {
        GallerySection("Typography") {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Display").textStyle(.display)
                Text("Title").textStyle(.title)
                Text("Headline").textStyle(.headline)
                Text("Body text for longer reading.").textStyle(.body)
                Text("Callout for secondary info").textStyle(.callout).foregroundStyle(.foamMuted)
                Text("CAPTION · 2H AGO").textStyle(.caption).foregroundStyle(.foamMuted)
                HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                    Text("87").textStyle(.scoreHuge)
                    Text("87").textStyle(.scoreSmall)
                }
            }
            .foregroundStyle(.foam)
        }
    }

    private var buttons: some View {
        GallerySection("Buttons") {
            PrimaryButton("Split the G", systemImage: "camera.fill") {}
            PrimaryButton("Tap to load", isLoading: isLoading) {
                isLoading = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    isLoading = false
                }
            }
            PrimaryButton("Disabled") {}.disabled(true)
            SecondaryButton("Join with code", systemImage: "number") {}
            DestructiveButton("Leave crew") {}
            DestructiveButton("Delete account", style: .filled) {}
        }
    }

    private var cards: some View {
        GallerySection("Card") {
            Card {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("October Split-off").textStyle(.title).foregroundStyle(.foam)
                    Text("Prize: loser buys the first round").textStyle(.callout).foregroundStyle(.foamMuted)
                }
            }
        }
    }

    private var forms: some View {
        GallerySection("Form fields") {
            FormField("Email", status: .help("We'll send you a 6-digit code.")) {
                TextField("you@example.com", text: $fieldText)
            }
            FormField("Username", status: .success("@wouter_a is available")) {
                TextField("username", text: .constant("wouter_a"))
            }
            FormField("Username", status: .error("That username is taken.")) {
                TextField("username", text: .constant("wouter"))
            }
            OneTimeCodeField(code: $code, isFocused: $isCodeFocused)
            HStack(spacing: Spacing.xl) {
                PintMark().frame(width: 56)
                PintMark(boundary: 0.22).frame(width: 56)
                PintMark(boundary: 0.6, showsTarget: false).frame(width: 56)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var avatars: some View {
        GallerySection("Avatars") {
            HStack(spacing: Spacing.m) {
                ForEach(Avatar.Size.allCases, id: \.self) { size in
                    Avatar(name: "Wouter Altepost", color: .clay, size: size)
                }
                Avatar(name: "Sam de Vries", color: .gold, size: .l, showsWinnerRing: true)
            }
            AvatarStack(people: AvatarItem.samples)
            AvatarStack(people: Array(AvatarItem.samples.prefix(3)), size: .xs)
        }
    }

    private var scores: some View {
        GallerySection("Scores and tiers") {
            ForEach([(100, Tier.perfect), (92, .excellent), (74, .good), (51, .decent), (22, .miss)], id: \.0) { score, tier in
                HStack(spacing: Spacing.s) {
                    ScoreBadge(score: score, tier: tier)
                    TierLabel(tier: tier)
                }
            }
            NoGBadge()
        }
    }

    private var chips: some View {
        GallerySection("Chips") {
            HStack(spacing: Spacing.xs) {
                ForEach(["All", "Confirmed", "Unconfirmed"], id: \.self) { filter in
                    Chip(filter, isSelected: selectedChip == filter) { selectedChip = filter }
                }
            }
            SamplePintImage()
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(alignment: .top) {
                    Chip("At: The Dubliner", systemImage: "mappin.and.ellipse", style: .glass) {}
                        .padding(.top, Spacing.xs)
                }
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
    }

    private var countdowns: some View {
        GallerySection("Countdown") {
            CountdownText(target: countdownTarget, prefix: "Next scan in")
                .textStyle(.headline)
                .foregroundStyle(.foam)
            CountdownText(target: .now.addingTimeInterval(3 * 86_400 + 5 * 3_600), prefix: "Ends in")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
        }
    }

    private var states: some View {
        GallerySection("Loading, empty and error") {
            Card {
                HStack(spacing: Spacing.s) {
                    SkeletonBlock(width: 44, height: 44, cornerRadius: 22)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        SkeletonBlock(width: 160)
                        SkeletonBlock(width: 100, height: 12)
                    }
                }
            }
            Card {
                EmptyState(
                    systemImage: "person.3",
                    title: "Start a crew or join one",
                    message: "Crews compete on who splits the G best.",
                    actionTitle: "Create crew",
                    action: {}
                )
                .frame(height: 320)
            }
            ErrorBanner(message: "Couldn't load your crews.") {}
        }
    }

    private var overlay: some View {
        GallerySection("Scan photo overlay") {
            SamplePintImage()
                .overlay {
                    ScanPhotoOverlay(
                        targetY: SamplePintImage.targetY,
                        measuredY: SamplePintImage.measurements.boundaryY ?? 0,
                        targetProgress: targetProgress,
                        measuredProgress: measuredProgress,
                        debugMeasurements: showsMeasurements ? SamplePintImage.measurements : nil
                    )
                    .opacity(overlayOpacity)
                }
                .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))

            Toggle("Show measurements", isOn: $showsMeasurements)
                .textStyle(.body)
                .foregroundStyle(.foam)
                .tint(.gold)
            SecondaryButton("Replay reveal", systemImage: "arrow.counterclockwise") {
                replayReveal()
            }
        }
    }

    private var loader: some View {
        GallerySection("Pint loader") {
            PintLoader(pintBox: SamplePintImage.glassBox) {
                SamplePintImage()
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
            PintLoaderCaption()
        }
    }

    // MARK: Reveal

    /// Gold line draws (0.4 s), then the cream line (0.4 s). Under Reduce Motion both fade in together.
    private func replayReveal() {
        targetProgress = 0
        measuredProgress = 0
        overlayOpacity = 0
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            if reduceMotion {
                targetProgress = 1
                measuredProgress = 1
                withAnimation(Motion.fade) { overlayOpacity = 1 }
                return
            }
            overlayOpacity = 1
            withAnimation(.easeOut(duration: 0.4)) {
                targetProgress = 1
            } completion: {
                withAnimation(.easeOut(duration: 0.4)) { measuredProgress = 1 }
            }
        }
    }
}

private struct GallerySection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title)
                .textStyle(.title)
                .foregroundStyle(.foam)
            content
        }
    }
}

#Preview {
    NavigationStack {
        ComponentGalleryView()
    }
    .preferredColorScheme(.dark)
}
#endif
