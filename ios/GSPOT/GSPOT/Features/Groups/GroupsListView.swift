import SwiftUI

/// Everything the Groups tab can push.
enum CrewRoute: Hashable {
    case crew(UUID)
    case leaderboard(Competition)
    case memberScans(Competition, Standing)
    case scan(Scan)
    case event(eventId: UUID, crewId: UUID)
    /// Everyone on Splitsy (feedback round 7).
    case global
}

@Observable @MainActor
final class GroupsListModel {
    enum State: Equatable {
        case loading
        case loaded([Crew])
        case failed(String)
    }

    private(set) var state: State = .loading
    var isCreatePresented = false
    var isJoinPresented = false

    let groups: any GroupService

    init(groups: any GroupService) {
        self.groups = groups
    }

    var crews: [Crew] {
        if case .loaded(let crews) = state { crews } else { [] }
    }

    /// Keeps what's on screen while refreshing, so coming back to the tab doesn't flash a skeleton.
    func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            state = .loaded(try await groups.myCrews())
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load your crews.")
        }
    }

    /// Shows a crew created or joined from this tab right away, before the next refresh.
    func insert(_ crew: Crew) {
        var crews = crews.filter { $0.id != crew.id }
        crews.insert(crew, at: 0)
        state = .loaded(crews)
    }

    func crew(_ id: UUID) -> Crew? {
        crews.first { $0.id == id }
    }
}

/// The Groups tab: your crews with their competition status, plus Create and Join.
struct GroupsListView: View {
    let profile: Profile
    @Binding var path: [CrewRoute]
    /// Changes when crews may be stale (the scanner closed, a crew was joined from a link).
    var refreshToken = 0

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: GroupsListModel?
    @State private var global: GlobalLeaderboardModel?
    @Namespace private var scanZoom

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let model {
                    content(model)
                } else {
                    Color.clear
                }
            }
            .screenBackground()
            .navigationTitle("Groups")
            .toolbar { toolbar }
            .navigationDestination(for: CrewRoute.self, destination: destination)
        }
        .onAppear {
            if model == nil { model = GroupsListModel(groups: environment.groups) }
            if global == nil { global = GlobalLeaderboardModel(service: environment.competitions) }
        }
        .task(id: "\(model == nil)-\(refreshToken)-\(path.isEmpty)") {
            // Refresh when the tab opens, when the scanner closes, and on the way back from a crew.
            if path.isEmpty {
                async let board: Void? = global?.load()
                await model?.load()
                _ = await board
                if let crews = model?.crews {
                    await environment.reminders.syncRoundEnds(crews: crews, me: profile.id)
                }
            }
        }
        .sheet(isPresented: Binding(get: { model?.isCreatePresented ?? false }, set: { model?.isCreatePresented = $0 })) {
            CreateCrewSheet(model: CreateCrewModel(groups: environment.groups, photos: environment.photos)) { crew in
                model?.isCreatePresented = false
                open(crew)
                if crew.roundLength == .custom {
                    Task { await environment.reminders.refreshRoundEnds(groups: environment.groups, me: profile.id) }
                }
            }
        }
        .sheet(isPresented: Binding(get: { model?.isJoinPresented ?? false }, set: { model?.isJoinPresented = $0 })) {
            JoinCrewSheet(model: JoinCrewModel(groups: environment.groups)) { crew in
                model?.isJoinPresented = false
                open(crew)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let model, !model.crews.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("New crew", systemImage: "plus") { model.isCreatePresented = true }
                    Button("Join with code", systemImage: "number") { model.isJoinPresented = true }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add a crew")
            }
        }
    }

    @ViewBuilder
    private func content(_ model: GroupsListModel) -> some View {
        switch model.state {
        case .loading:
            ScrollView {
                VStack(spacing: Spacing.s) {
                    ForEach(0..<3, id: \.self) { _ in CrewRowSkeleton() }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
            }
            .accessibilityElement()
            .accessibilityLabel("Loading your crews")
        case .failed(let message):
            VStack {
                ErrorBanner(message: message) { await model.load() }
                Spacer()
            }
            .padding(Spacing.screen)
        case .loaded(let crews) where crews.isEmpty:
            // Scrolls so the two buttons stay reachable at large text sizes; centred when it fits.
            ScrollView {
                VStack(spacing: Spacing.l) {
                    globalCard
                        .padding(.horizontal, Spacing.screen)
                    EmptyState(
                        systemImage: "person.3",
                        title: "Start a crew or join one",
                        message: "Crews compete on who splits the G best. Invite friends with a code."
                    )
                    VStack(spacing: Spacing.xs) {
                        PrimaryButton("Start a crew", systemImage: "plus") { model.isCreatePresented = true }
                        SecondaryButton("Join with code", systemImage: "number") { model.isJoinPresented = true }
                    }
                    .padding(.horizontal, Spacing.screen)
                }
                .padding(.vertical, Spacing.l)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
        case .loaded(let crews):
            ScrollView {
                LazyVStack(spacing: Spacing.s) {
                    globalCard
                    ForEach(crews) { crew in
                        NavigationLink(value: CrewRoute.crew(crew.id)) {
                            CrewRow(crew: crew)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .animation(Motion.respecting(reduceMotion, Motion.standard), value: crews)
            }
            .refreshable { await model.load() }
        }
    }

    @ViewBuilder
    private var globalCard: some View {
        if let global {
            NavigationLink(value: CrewRoute.global) {
                GlobalLeaderboardCard(model: global, isHidden: !profile.onGlobalLeaderboard)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func destination(_ route: CrewRoute) -> some View {
        switch route {
        case .global:
            GlobalLeaderboardView(me: profile.id, isHidden: !profile.onGlobalLeaderboard, service: environment.competitions)
        case .crew(let id):
            GroupDetailView(
                crewId: id, initialCrew: model?.crew(id), me: profile, scanZoom: scanZoom, environment: environment,
                push: { path.append($0) }
            )
        case .leaderboard(let competition):
            LeaderboardView(competition: competition, me: profile.id, environment: environment)
        case .memberScans(let competition, let standing):
            MemberScansView(competition: competition, standing: standing, me: profile.id, scanZoom: scanZoom, environment: environment)
        case .scan(let scan):
            ScanDetailView(scan: scan, service: environment.scans)
                .navigationTransition(.zoom(sourceID: scan.id, in: scanZoom))
        case .event(let eventId, let crewId):
            EventDetailView(eventId: eventId, crewId: crewId, me: profile.id, environment: environment)
        }
    }

    private func open(_ crew: Crew) {
        model?.insert(crew)
        path = [.crew(crew.id)]
    }
}

/// One crew in the list: photo or emoji, name, members and what the competition is doing.
struct CrewRow: View {
    let crew: Crew

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title) private var emojiSize: CGFloat = 30
    @ScaledMetric(relativeTo: .title) private var emojiCircle: CGFloat = 52

    var body: some View {
        Card {
            HStack(spacing: Spacing.s) {
                // At accessibility sizes the emoji sits above the text, so the name gets the full width.
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
                    : AnyLayout(HStackLayout(spacing: Spacing.s))
                layout {
                    if crew.photoPath != nil {
                        CrewThumbnail(crew: crew, size: emojiCircle)
                    } else {
                        Text(crew.emoji)
                            .font(.system(size: emojiSize))
                            .frame(width: emojiCircle, height: emojiCircle)
                            .background(Color.surfaceRaised, in: Circle())
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(crew.name)
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                            .lineLimit(3)
                        CompetitionStatusLine(competition: crew.currentCompetition())
                    }
                }
                Spacer(minLength: Spacing.xs)
                if !dynamicTypeSize.isAccessibilitySize {
                    AvatarStack(people: crew.sortedMembers.map(\.avatarItem), size: .xs, maxVisible: 3)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.foamFaint)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The round's title over a live "Ends in 2d 4h", or a quiet note between rounds.
struct CompetitionStatusLine: View {
    let competition: Competition?

    var body: some View {
        if let competition {
            VStack(alignment: .leading, spacing: 2) {
                Label {
                    Text(competition.isOngoing ? "Ongoing leaderboard" : competition.title).lineLimit(2)
                } icon: {
                    Image(systemName: "trophy.fill").foregroundStyle(.gold)
                }
                .labelStyle(.titleAndIcon)
                if competition.isOngoing {
                    Text("No end date")
                } else {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let upcoming = competition.status(at: context.date) == .upcoming
                        CountdownText(target: upcoming ? competition.startsAt : competition.endsAt, prefix: upcoming ? "Starts in" : "Ends in")
                            .lineLimit(2)
                    }
                }
            }
            .textStyle(.callout)
            .foregroundStyle(.foamMuted)
        } else {
            Text("Next round starting")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
        }
    }
}

private struct CrewRowSkeleton: View {
    var body: some View {
        Card {
            HStack(spacing: Spacing.s) {
                SkeletonBlock(width: 52, height: 52, cornerRadius: 26)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    SkeletonBlock(width: 140)
                    SkeletonBlock(width: 200, height: 12)
                }
            }
        }
    }
}

#Preview("Crews") {
    @Previewable @State var path: [CrewRoute] = []
    GroupsListView(profile: .sample, path: $path)
        .previewEnvironment(.mockSignedIn())
        .preferredColorScheme(.dark)
}

#Preview("Empty") {
    @Previewable @State var path: [CrewRoute] = []
    GroupsListView(profile: .sample, path: $path)
        .previewEnvironment(.mock(groups: MockGroupService(crews: [])))
        .preferredColorScheme(.dark)
}
