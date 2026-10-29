import SwiftUI

@Observable @MainActor
final class LeaderboardModel {
    enum State: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var competition: Competition
    private(set) var standings: [Standing] = []
    /// Members who just moved up, for a short gold pulse on their row.
    private(set) var risers: Set<UUID> = []
    var celebration: PastCompetition?
    var actionError: String?
    private(set) var isDeleted = false

    let me: UUID
    private let service: any CompetitionService
    private let groups: any GroupService
    private let store: LocalStore
    private var refreshTask: Task<Void, Never>?

    init(competition: Competition, me: UUID, service: any CompetitionService, groups: any GroupService, store: LocalStore) {
        self.competition = competition
        self.me = me
        self.service = service
        self.groups = groups
        self.store = store
    }

    var podium: [Standing] { Array(standings.filter(\.hasScored).prefix(3)) }
    var rest: [Standing] {
        let onPodium = Set(podium.map(\.id))
        return standings.filter { !onPodium.contains($0.id) }
    }

    var canEdit: Bool { competition.isEditable(by: me) }
    var canDelete: Bool { competition.createdBy == me }

    func load() async {
        do {
            let rows = try await service.standings(competitionId: competition.id)
            apply(rows)
            state = .loaded
        } catch {
            if state != .loaded { state = .failed(error.errorDescription ?? "Couldn't load the leaderboard.") }
        }
        checkCelebration()
    }

    private func apply(_ rows: [Standing]) {
        let previous = Dictionary(uniqueKeysWithValues: standings.map { ($0.userId, $0.rank) })
        let moved = rows.filter { row in previous[row.userId].map { row.rank < $0 } ?? false }.map(\.userId)
        standings = rows
        guard !moved.isEmpty else { return }
        risers.formUnion(moved)
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            risers.subtract(moved)
        }
    }

    /// Realtime on members' scans plus a refetch at the start and end, while the screen is visible.
    func followLive() async {
        guard competition.status() != .ended else { return }
        await withDiscardingTaskGroup { group in
            group.addTask { await self.followRealtime() }
            group.addTask { await self.refreshAtBoundaries() }
        }
    }

    private func followRealtime() async {
        while !Task.isCancelled, competition.status() != .ended {
            let memberIds = standings.map(\.userId)
            guard !memberIds.isEmpty else {
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            for await event in groups.liveUpdates(crewId: competition.groupId, memberIds: memberIds) {
                switch event {
                case .scanChanged:
                    refreshTask?.cancel()
                    refreshTask = Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled else { return }
                        await load()
                    }
                case .membersChanged:
                    await load()
                }
                // Someone joined or left: resubscribe with the new member list (order doesn't matter).
                if Set(standings.map(\.userId)) != Set(memberIds) { break }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func refreshAtBoundaries() async {
        while !Task.isCancelled, competition.status() != .ended {
            let next = competition.status() == .upcoming ? competition.startsAt : competition.endsAt
            do {
                try await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 1)))
            } catch {
                return
            }
            await load()
        }
    }

    // MARK: Celebration

    private func checkCelebration() {
        guard competition.status() == .ended, celebration == nil, !store.hasSeenCelebration(for: competition.id) else { return }
        let winners = standings.filter { $0.rank == 1 && $0.hasScored }.map {
            PastCompetition.Winner(
                userId: $0.userId, username: $0.username, displayName: $0.displayName,
                avatarColor: $0.avatarColor, average: $0.average, qualified: $0.qualified
            )
        }
        guard !winners.isEmpty, standings.contains(where: { $0.userId == me }) else { return }
        celebration = PastCompetition(competition: competition, winners: winners)
    }

    func celebrationDismissed() {
        store.markCelebrationSeen(for: competition.id)
        celebration = nil
    }

    // MARK: Creator actions

    func edited(_ competition: Competition) {
        self.competition = competition
        Task { await load() }
    }

    func delete() async {
        do {
            try await service.delete(id: competition.id)
            isDeleted = true
        } catch {
            actionError = error.errorDescription
        }
    }
}

/// Podium for the top 3, then everyone else. Your row is highlighted, unqualified rows are dimmed,
/// and rows reorder live as crew mates scan.
struct LeaderboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var model: LeaderboardModel
    @State private var isEditPresented = false
    @State private var isDeleteConfirmationPresented = false
    private let environment: AppEnvironment

    init(competition: Competition, me: UUID, environment: AppEnvironment) {
        self.environment = environment
        _model = State(initialValue: LeaderboardModel(
            competition: competition, me: me, service: environment.competitions,
            groups: environment.groups, store: environment.store
        ))
    }

    var body: some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                CompetitionHeaderCard(competition: model.competition)
                content
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
        }
        .screenBackground()
        .navigationTitle(model.competition.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task { await model.load() }
        .task { await model.followLive() }
        .refreshable { await model.load() }
        .onChange(of: model.isDeleted) { _, deleted in
            if deleted { dismiss() }
        }
        .sheet(isPresented: $isEditPresented) {
            CompetitionFormSheet(model: CompetitionFormModel(mode: .edit(model.competition), service: environment.competitions)) { saved in
                isEditPresented = false
                model.edited(saved)
            }
        }
        .fullScreenCover(item: $model.celebration) { past in
            WinnerCelebrationView(past: past, me: model.me) { model.celebrationDismissed() }
        }
        .confirmationDialog("Delete this competition?", isPresented: $isDeleteConfirmationPresented, titleVisibility: .visible) {
            Button("Delete competition", role: .destructive) { Task { await model.delete() } }
        } message: {
            Text("The leaderboard goes for everyone. Scans stay.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
        .sensoryFeedback(Haptics.error, trigger: model.actionError) { _, new in new != nil }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            VStack(spacing: Spacing.s) {
                SkeletonBlock(height: 200, cornerRadius: Radius.card)
                ForEach(0..<3, id: \.self) { _ in SkeletonBlock(height: 60, cornerRadius: Radius.chip) }
            }
            .accessibilityElement()
            .accessibilityLabel("Loading the leaderboard")
        case .failed(let message):
            ErrorBanner(message: message) { Task { await model.load() } }
        case .loaded:
            // At accessibility sizes the podium columns get too narrow, so the top 3 join the list instead.
            let listed = dynamicTypeSize.isAccessibilitySize ? model.podium + model.rest : model.rest
            if model.podium.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(model.competition.status() == .upcoming ? "Not started yet" : "No counted splits yet")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Text("Scored scans at a bar during the competition count. The best split of each night goes on the board.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                }
            } else if !dynamicTypeSize.isAccessibilitySize {
                Podium(competition: model.competition, standings: model.podium, me: model.me)
            }
            if !listed.isEmpty {
                VStack(spacing: Spacing.xs) {
                    ForEach(listed) { standing in
                        NavigationLink(value: CrewRoute.memberScans(model.competition, standing)) {
                            StandingRow(
                                standing: standing,
                                minNights: model.competition.minNights,
                                isMe: standing.userId == model.me,
                                isRising: model.risers.contains(standing.userId)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.standings)
            }
            rulesFootnote
        }
    }

    private var rulesFootnote: some View {
        let c = model.competition
        return Text("Score: the average of each member's best \(c.topN) nights, using the best split of each night. \(c.minNights == 1 ? "1 night" : "\(c.minNights) nights") to qualify. Only scored scans at a bar count.")
            .textStyle(.caption)
            .foregroundStyle(.foamMuted)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if model.canEdit || model.canDelete {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if model.canEdit {
                        Button("Edit", systemImage: "pencil") { isEditPresented = true }
                    }
                    if model.canDelete {
                        Button("Delete competition", systemImage: "trash", role: .destructive) {
                            isDeleteConfirmationPresented = true
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Competition options")
            }
        }
    }
}

/// Countdown and prize.
struct CompetitionHeaderCard: View {
    let competition: Competition

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let status = competition.status(at: context.date)
            Card {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(caption(status))
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .textCase(.uppercase)
                        if status == .ended {
                            Text(competition.endsAt.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                                .textStyle(.title)
                                .foregroundStyle(.foam)
                        } else {
                            CountdownText(target: status == .upcoming ? competition.startsAt : competition.endsAt)
                                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                                .foregroundStyle(.foam)
                        }
                    }
                    HStack(alignment: .top, spacing: Spacing.xs) {
                        Image(systemName: "gift.fill")
                            .foregroundStyle(.gold)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Prize")
                                .textStyle(.caption)
                                .foregroundStyle(.foamMuted)
                                .textCase(.uppercase)
                            Text(competition.prizeText)
                                .textStyle(.body)
                                .foregroundStyle(.foam)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func caption(_ status: Competition.Status) -> String {
        switch status {
        case .upcoming: "Starts in"
        case .active: "Ends in"
        case .ended: "Ended"
        }
    }
}

/// The top 3, as 2-1-3 columns that rise in.
struct Podium: View {
    let competition: Competition
    let standings: [Standing]
    let me: UUID

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false
    @ScaledMetric(relativeTo: .title) private var firstHeight: CGFloat = 112
    @ScaledMetric(relativeTo: .title) private var secondHeight: CGFloat = 84
    @ScaledMetric(relativeTo: .title) private var thirdHeight: CGFloat = 64

    var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.xs) {
            ForEach(Array(order.enumerated()), id: \.element.id) { index, standing in
                NavigationLink(value: CrewRoute.memberScans(competition, standing)) {
                    column(standing, place: index)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { hasAppeared = true }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: standings)
    }

    /// 2nd on the left, 1st in the middle, 3rd on the right.
    private var order: [Standing] {
        switch standings.count {
        case 3: [standings[1], standings[0], standings[2]]
        case 2: [standings[1], standings[0]]
        default: standings
        }
    }

    private func column(_ standing: Standing, place: Int) -> some View {
        let isFirst = standing.rank == 1
        let height = isFirst ? firstHeight : (standing.rank == 2 ? secondHeight : thirdHeight)
        let delay = Double(place) * 0.08

        return VStack(spacing: Spacing.xs) {
            ZStack(alignment: .top) {
                Avatar(name: standing.displayName, color: standing.avatarColor, size: isFirst ? .l : .m, showsWinnerRing: isFirst)
                    .padding(.top, isFirst ? 18 : 0)
                if isFirst {
                    Image(systemName: "crown.fill")
                        .font(.title3)
                        .foregroundStyle(.gold)
                        .offset(y: -6)
                        .accessibilityHidden(true)
                }
            }
            Text(standing.userId == me ? "You" : CompetitionCopy.firstName(standing.displayName))
                .textStyle(.headline)
                .foregroundStyle(.foam)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(CompetitionCopy.average(standing.average))
                .textStyle(.scoreSmall)
                .foregroundStyle(isFirst ? .gold : .foam)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: standing.average ?? 0))
            RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                .fill(isFirst ? Color.gold.opacity(0.22) : Color.surfaceRaised)
                .overlay(alignment: .top) {
                    Text("\(standing.rank)")
                        .font(.system(.title, design: .rounded, weight: .black))
                        .foregroundStyle(isFirst ? .gold : .foamMuted)
                        .padding(.top, Spacing.xs)
                }
                .frame(height: height)
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .strokeBorder(isFirst ? Color.gold.opacity(0.5) : Color.hairline, lineWidth: 1)
                }
        }
        .frame(maxWidth: .infinity)
        .opacity(hasAppeared ? (standing.qualified ? 1 : 0.55) : 0)
        .offset(y: hasAppeared || reduceMotion ? 0 : 40)
        .animation(Motion.respecting(reduceMotion, Motion.playful).delay(reduceMotion ? 0 : delay), value: hasAppeared)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Place \(standing.rank): \(standing.displayName), average \(CompetitionCopy.average(standing.average))\(standing.qualified ? "" : ", not qualified yet")")
    }
}

/// Rank, avatar, name, nights and average. Dimmed until qualified; your own row is raised.
struct StandingRow: View {
    let standing: Standing
    let minNights: Int
    let isMe: Bool
    var isRising = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text("\(standing.rank)")
                .textStyle(.scoreSmall)
                .foregroundStyle(.foamMuted)
                .frame(minWidth: 24, alignment: .leading)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(standing.rank)))
            Avatar(name: standing.displayName, color: standing.avatarColor, size: .s)
            VStack(alignment: .leading, spacing: 2) {
                Text(isMe ? "\(standing.displayName) (you)" : standing.displayName)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(2)
                Text(CompetitionCopy.nights(standing, minNights: minNights))
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                // At accessibility sizes the average goes under the name, leaving the name the full width.
                if dynamicTypeSize.isAccessibilitySize { average }
            }
            Spacer(minLength: 0)
            if !dynamicTypeSize.isAccessibilitySize { average }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.foamFaint)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.s)
        .frame(minHeight: 60)
        .background(isMe ? Color.surfaceRaised : Color.surface, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                .strokeBorder(isRising ? Color.gold : (isMe ? Color.foam.opacity(0.35) : Color.hairline), lineWidth: isRising ? 2 : 1)
        }
        .shadow(color: isRising && !reduceMotion ? Color.gold.opacity(0.45) : .clear, radius: 10)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: isRising)
        .opacity(standing.qualified ? 1 : 0.6)
        .contentShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var average: some View {
        Text(CompetitionCopy.average(standing.average))
            .textStyle(.scoreSmall)
            .foregroundStyle(.foam)
            .contentTransition(reduceMotion ? .opacity : .numericText(value: standing.average ?? 0))
            .accessibilityLabel(standing.average == nil ? "no average yet" : "average \(CompetitionCopy.average(standing.average))")
    }
}

#Preview("Leaderboard") {
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        LeaderboardView(competition: .sample, me: Profile.sample.id, environment: environment)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}
