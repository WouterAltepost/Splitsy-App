import SwiftUI

/// Earned and locked badges, and the moment a new one is earned (once per badge per device).
@Observable @MainActor
final class BadgesModel {
    enum State: Equatable {
        case loading
        case loaded([EarnedBadge])
        case failed(String)
    }

    private(set) var state: State = .loading
    /// A badge earned since this device last showed one; drives the unlock sheet.
    var unlocked: BadgeKind?
    /// Bar tips that checked out (and on your own profile, strikes), under the badges (feedback round 6).
    private(set) var tips: MapTipSummary?

    private let profiles: any ProfileService
    private let bars: (any BarService)?
    private let store: LocalStore
    private let userId: UUID
    /// Only your own badges get an unlock moment.
    let isMe: Bool

    init(profiles: any ProfileService, bars: (any BarService)? = nil, store: LocalStore, userId: UUID, isMe: Bool = true) {
        self.profiles = profiles
        self.bars = bars
        self.store = store
        self.userId = userId
        self.isMe = isMe
    }

    func load() async {
        if case .loaded = state {} else { state = .loading }
        if let bars { tips = try? await bars.mapTipSummary(userId: userId) }
        do {
            let badges = try await profiles.badges(userId: userId)
            state = .loaded(badges)
            announceNew(badges)
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load your badges.")
        }
    }

    func earned(_ kind: BadgeKind) -> EarnedBadge? {
        guard case .loaded(let badges) = state else { return nil }
        return badges.first { $0.kind == kind }
    }

    /// Earned badges, newest first.
    var earnedKinds: [BadgeKind] {
        guard case .loaded(let badges) = state else { return [] }
        return badges.sorted { $0.earnedAt > $1.earnedAt }.compactMap(\.kind)
    }

    /// Not earned yet, in the list's order.
    var lockedKinds: [BadgeKind] {
        let earned = Set(earnedKinds)
        return BadgeKind.allCases.filter { !earned.contains($0) }
    }

    /// The card's three (feedback round 7): the newest earned, topped up with the next ones to earn.
    var previewKinds: [BadgeKind] {
        Array((earnedKinds + lockedKinds).prefix(3))
    }

    private func announceNew(_ badges: [EarnedBadge]) {
        guard isMe, unlocked == nil else { return }
        let seen = store.seenBadges
        // The newest one not shown yet. "Crowned" can come and go; it only gets its moment once.
        unlocked = badges.reversed().compactMap(\.kind).first { !seen.contains($0.rawValue) }
    }

    func unlockDismissed() {
        guard case .loaded(let badges) = state else { return }
        store.seenBadges.formUnion(badges.map(\.badge))
        unlocked = nil
    }
}

/// The profile's badges: three of them, and the rest one tap away (feedback round 7).
struct BadgesCard: View {
    let model: BadgesModel

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.xs, alignment: .top), count: count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            switch model.state {
            case .loading:
                header(count: nil)
                LazyVGrid(columns: columns, spacing: Spacing.xs) {
                    ForEach(0..<3, id: \.self) { _ in
                        SkeletonBlock(height: 118, cornerRadius: Radius.card)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Loading badges")
            case .failed(let message):
                header(count: nil)
                ErrorBanner(message: message) { await model.load() }
            case .loaded:
                NavigationLink {
                    AllBadgesView(model: model)
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        header(count: model.earnedKinds.count)
                        LazyVGrid(columns: columns, spacing: Spacing.xs) {
                            ForEach(model.previewKinds, id: \.self) { kind in
                                BadgeTile(kind: kind, earned: model.earned(kind))
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows all badges")
                if let tips = model.tips, tips.confirmed > 0 || tips.strikes > 0 {
                    BadgeTipsLine(tips: tips, isMe: model.isMe)
                }
            }
        }
    }

    /// "Badges" with "5 of 17 ›" once loaded.
    private func header(count: Int?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Badges")
                .textStyle(.title)
                .foregroundStyle(.foam)
            Spacer()
            if let count {
                HStack(spacing: Spacing.xxs) {
                    Text("\(count) of \(BadgeKind.allCases.count)")
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
            }
        }
    }
}

/// Every badge: the ones earned (newest first), then the ones still to earn (feedback round 7).
struct AllBadgesView: View {
    let model: BadgesModel

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.xs, alignment: .top), count: count)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if let tips = model.tips, tips.confirmed > 0 || tips.strikes > 0 {
                    BadgeTipsLine(tips: tips, isMe: model.isMe)
                }
                if !model.earnedKinds.isEmpty {
                    section("Earned", kinds: model.earnedKinds)
                }
                if !model.lockedKinds.isEmpty {
                    section(model.earnedKinds.isEmpty ? "To earn" : "Still to earn", kinds: model.lockedKinds)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
        }
        .screenBackground()
        .navigationTitle("Badges")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, kinds: [BadgeKind]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title)
                .textStyle(.headline)
                .foregroundStyle(.foamMuted)
            LazyVGrid(columns: columns, spacing: Spacing.xs) {
                ForEach(kinds, id: \.self) { kind in
                    BadgeTile(kind: kind, earned: model.earned(kind))
                }
            }
        }
    }
}

/// "3 bar tips checked out", and on your own profile any strikes.
private struct BadgeTipsLine: View {
    let tips: MapTipSummary
    let isMe: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Label(tips.confirmed == 1 ? "1 bar tip checked out" : "\(tips.confirmed) bar tips checked out", systemImage: "binoculars.fill")
                .textStyle(.callout)
                .foregroundStyle(.foam)
            if isMe, tips.strikes > 0 {
                Text(tips.lockedUntil.map { "Bar tips are paused until \($0.formatted(date: .abbreviated, time: .omitted)): \(tips.strikes) weren't right." }
                     ?? "\(tips.strikes) of \(MapTipNotice.strikeLimit) tips weren't right in the last 90 days. At \(MapTipNotice.strikeLimit), suggesting and reporting pauses for 30 days.")
                    .textStyle(.caption)
                    .foregroundStyle(tips.lockedUntil == nil ? Color.foamMuted : Color.ruby)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BadgeTile: View {
    let kind: BadgeKind
    let earned: EarnedBadge?

    var body: some View {
        VStack(spacing: Spacing.xs) {
            BadgeMedal(kind: kind, isEarned: earned != nil, size: 44)
            Text(kind.title)
                .textStyle(.headline)
                .foregroundStyle(earned != nil ? Color.foam : Color.foamMuted)
                .multilineTextAlignment(.center)
            Text(earned.map { $0.earnedAt.formatted(.dateTime.day().month(.abbreviated)) } ?? kind.detail)
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .top)
        .background(.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(earned != nil ? Color.gold.opacity(0.5) : Color.hairline, lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(earned != nil ? "\(kind.title), earned" : "\(kind.title), locked. \(kind.detail)")
    }
}

/// A round medal: gold when earned, a faint outline while locked.
struct BadgeMedal: View {
    let kind: BadgeKind
    let isEarned: Bool
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: kind.systemImage)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(isEarned ? Color.stout : Color.foamFaint)
            .frame(width: size, height: size)
            .background {
                if isEarned {
                    Circle().fill(LinearGradient(colors: [.goldGlow, .gold], startPoint: .top, endPoint: .bottom))
                } else {
                    Circle().strokeBorder(Color.foamFaint, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
            .accessibilityHidden(true)
    }
}

/// "New badge": the medal pops in with a foam burst and a success haptic.
struct BadgeUnlockedSheet: View {
    let kind: BadgeKind
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        VStack(spacing: Spacing.l) {
            Spacer(minLength: 0)
            ZStack {
                if !reduceMotion, isShown { FoamBurst() }
                BadgeMedal(kind: kind, isEarned: true, size: 112)
                    .scaleEffect(isShown || reduceMotion ? 1 : 0.4)
                    .opacity(isShown ? 1 : 0)
            }
            .frame(height: 180)
            VStack(spacing: Spacing.xs) {
                Text("New badge")
                    .textStyle(.caption)
                    .foregroundStyle(.gold)
                    .textCase(.uppercase)
                Text(kind.title)
                    .textStyle(.display)
                    .foregroundStyle(.foam)
                Text(kind.detail)
                    .textStyle(.body)
                    .foregroundStyle(.foamMuted)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
            PrimaryButton("Nice", action: onDone)
        }
        .padding(Spacing.screen)
        .screenBackground()
        .presentationDetents([.medium])
        .presentationBackground(Color.stout)
        .sensoryFeedback(Haptics.success, trigger: isShown) { _, shown in shown }
        .onAppear {
            withAnimation(Motion.respecting(reduceMotion, Motion.playful).delay(0.15)) { isShown = true }
        }
        .accessibilityElement(children: .contain)
    }
}

#Preview("Badges") {
    let model = BadgesModel(profiles: MockProfileService(), store: .ephemeral(), userId: Profile.sample.id)
    ScrollView { BadgesCard(model: model).padding(Spacing.screen) }
        .screenBackground()
        .task { await model.load() }
        .preferredColorScheme(.dark)
}

#Preview("Unlocked") {
    Color.stout.sheet(isPresented: .constant(true)) {
        BadgeUnlockedSheet(kind: .hatTrick) {}
    }
    .preferredColorScheme(.dark)
}
