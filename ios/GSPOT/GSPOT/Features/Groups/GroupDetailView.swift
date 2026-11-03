import SwiftUI
import UIKit

/// One crew, top to bottom as in SPEC 4.4: header with invite, the running round, upcoming plans, recent splits,
/// members, past rounds. Built as a `List` so the owner can swipe members away.
struct GroupDetailView: View {
    let scanZoom: Namespace.ID
    /// Pushes onto the Groups tab's stack (event cards hold buttons, so they can't be one big link).
    let push: (CrewRoute) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var emojiSize: CGFloat = 52
    @ScaledMetric(relativeTo: .largeTitle) private var emojiCircle: CGFloat = 96
    @State private var model: GroupDetailModel
    @State private var events: CrewEventsModel
    @State private var isSettingsPresented = false
    @State private var isLeaveConfirmationPresented = false
    @State private var isNewCodeConfirmationPresented = false
    @State private var memberToRemove: CrewMember?

    /// Takes the environment directly: the model needs its services when it's created.
    init(
        crewId: UUID,
        initialCrew: Crew?,
        me: Profile,
        scanZoom: Namespace.ID,
        environment: AppEnvironment,
        push: @escaping (CrewRoute) -> Void = { _ in }
    ) {
        self.scanZoom = scanZoom
        self.push = push
        _events = State(initialValue: CrewEventsModel(
            crewId: crewId, me: me.id, events: environment.events, reminders: environment.reminders
        ))
        _model = State(initialValue: GroupDetailModel(
            crewId: crewId,
            initialCrew: initialCrew,
            me: me.id,
            groups: environment.groups,
            competitions: environment.competitions,
            scans: environment.scans,
            store: environment.store
        ))
    }

    var body: some View {
        @Bindable var model = model
        @Bindable var events = events

        content
            .screenBackground()
            .navigationTitle(model.crew?.name ?? "Crew")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .task { await model.load() }
            .task { await model.followLive() }
            // Also reruns when coming back from a plan's detail screen, which may have changed it.
            .task { await events.load() }
            .task { await events.followLive() }
            .refreshable {
                await model.refresh(showsErrors: true)
                await events.refresh(showsErrors: true)
            }
            .onChange(of: model.didLeave) { _, left in
                if left { dismiss() }
            }
            .sheet(isPresented: $isSettingsPresented) {
                if let crew = model.crew {
                    CrewSettingsSheet(model: CrewSettingsModel(crew: crew, groups: model.groups)) {
                        isSettingsPresented = false
                        model.settingsSaved()
                    }
                }
            }
            .sheet(isPresented: $model.isChallengePresented) {
                ChallengeSheet(model: ChallengeModel(crewId: model.crewId, members: model.challengeable, competitions: model.competitions)) {
                    model.challengeSent()
                }
            }
            .sheet(item: $events.form) { request in
                EventFormSheet(model: EventFormModel(mode: request.mode, service: events.events)) { saved in
                    events.saved(saved)
                }
            }
            .sheet(isPresented: $events.isPrimerPresented) {
                ReminderPrimerView(onAllow: events.primerAllowed, onNotNow: events.primerDeclined)
            }
            .alert("Couldn't save your answer", isPresented: Binding(get: { events.actionError != nil }, set: { if !$0 { events.actionError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(events.actionError ?? "")
            }
            .sensoryFeedback(Haptics.error, trigger: events.actionError) { _, new in new != nil }
            .fullScreenCover(item: $model.celebration) { past in
                WinnerCelebrationView(past: past, me: model.me) { model.celebrationDismissed() }
            }
            .alert("Something went wrong", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.actionError ?? "")
            }
            .sensoryFeedback(Haptics.error, trigger: model.actionError) { _, new in new != nil }
            .confirmationDialog("Leave \(model.crew?.name ?? "this crew")?", isPresented: $isLeaveConfirmationPresented, titleVisibility: .visible) {
                Button("Leave crew", role: .destructive) { Task { await model.leave() } }
            } message: {
                Text(leaveMessage)
            }
            .confirmationDialog("Make a new invite code?", isPresented: $isNewCodeConfirmationPresented, titleVisibility: .visible) {
                Button("New code") { Task { await model.regenerateCode() } }
            } message: {
                Text("The current code and link stop working. Members stay in the crew.")
            }
            .confirmationDialog(
                "Remove \(memberToRemove?.profile.displayName ?? "member")?",
                isPresented: Binding(get: { memberToRemove != nil }, set: { if !$0 { memberToRemove = nil } }),
                titleVisibility: .visible,
                presenting: memberToRemove
            ) { member in
                Button("Remove from crew", role: .destructive) { Task { await model.remove(member) } }
            } message: { _ in
                Text("They lose access to the crew straight away. They can rejoin with the invite code.")
            }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ScrollView {
                VStack(spacing: Spacing.m) {
                    SkeletonBlock(width: 96, height: 96, cornerRadius: 48)
                    SkeletonBlock(width: 180, height: 28)
                    SkeletonBlock(height: 160, cornerRadius: Radius.card)
                    SkeletonBlock(height: 72, cornerRadius: Radius.card)
                    SkeletonBlock(height: 72, cornerRadius: Radius.card)
                }
                .padding(Spacing.screen)
            }
            .accessibilityElement()
            .accessibilityLabel("Loading crew")
        case .failed(let message):
            VStack {
                ErrorBanner(message: message) { Task { await model.load() } }
                Spacer()
            }
            .padding(Spacing.screen)
        case .removed:
            VStack(spacing: Spacing.l) {
                EmptyState(
                    systemImage: "person.crop.circle.badge.xmark",
                    title: "You're no longer in this crew",
                    message: "The owner removed you, or you left on another device."
                )
                SecondaryButton("Back to groups") { dismiss() }
                    .padding(.horizontal, Spacing.screen)
            }
            .frame(maxHeight: .infinity)
        case .loaded:
            if let crew = model.crew {
                list(crew)
            }
        }
    }

    private func list(_ crew: Crew) -> some View {
        List {
            header(crew)
                .detailRow()

            competitionSection
                .detailRow()

            DuelsSection(model: model)
                .detailRow()

            Section {
                eventRows(crew)
            } header: {
                plansHeader
            }

            Section {
                splitRows
            } header: {
                sectionHeader("Recent splits")
            }

            Section {
                ForEach(crew.sortedMembers) { member in
                    memberRow(member, crew: crew)
                        .detailRow(vertical: Spacing.xxs)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if model.isOwner, member.userId != model.me {
                                Button("Remove", systemImage: "person.badge.minus", role: .destructive) {
                                    memberToRemove = member
                                }
                                .tint(.ruby)
                            }
                        }
                }
            } header: {
                sectionHeader("Members", trailing: "\(crew.members.count)/\(Crew.maxMembers)")
            }

            if !model.past.isEmpty || model.pastFailed {
                Section {
                    if model.pastFailed {
                        ErrorBanner(message: "Couldn't load past rounds.") { Task { await model.refresh() } }
                            .detailRow()
                    }
                    ForEach(model.past) { past in
                        RouteLink(.leaderboard(past.competition)) {
                            PastCompetitionRow(past: past)
                        }
                        .detailRow(vertical: Spacing.xxs)
                    }
                } header: {
                    sectionHeader("Past rounds")
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: crew.members)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.splits)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: events.upcoming)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: events.showsPast)
    }

    // MARK: Plans

    private var plansHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Upcoming")
                .textStyle(.title)
                .foregroundStyle(.foam)
            Spacer()
            if !events.upcoming.isEmpty {
                Button("Plan", systemImage: "plus", action: events.planNew)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .frame(minHeight: Spacing.minTouchTarget)
                    .accessibilityLabel("Plan a night")
            }
        }
        .padding(.top, Spacing.s)
        .listRowInsets(EdgeInsets(top: 0, leading: Spacing.screen, bottom: 0, trailing: Spacing.screen))
        .textCase(nil)
    }

    @ViewBuilder
    private func eventRows(_ crew: Crew) -> some View {
        switch events.state {
        case .loading:
            SkeletonBlock(height: 150, cornerRadius: Radius.card)
                .detailRow()
                .accessibilityElement()
                .accessibilityLabel("Loading plans")
        case .failed(let message):
            ErrorBanner(message: message) { Task { await events.load() } }
                .detailRow()
        case .loaded:
            if events.upcoming.isEmpty {
                NoPlansCard(action: events.planNew)
                    .detailRow()
            }
            ForEach(events.upcoming) { event in
                EventCard(
                    event: event,
                    members: crew.sortedMembers,
                    me: model.me,
                    onOpen: { push(.event(eventId: event.id, crewId: crew.id)) },
                    onRSVP: { events.rsvp($0, to: event.id) }
                )
                .detailRow()
            }
            pastEventsToggle
                .detailRow(vertical: 0)
            if events.showsPast {
                pastEventRows
            }
        }
    }

    private var pastEventsToggle: some View {
        Button {
            events.showsPast.toggle()
        } label: {
            HStack {
                Text("Past plans")
                    .textStyle(.headline)
                Spacer()
                // Under Reduce Motion the chevron swaps instead of turning.
                Image(systemName: reduceMotion && events.showsPast ? "chevron.up" : "chevron.down")
                    .rotationEffect(.degrees(events.showsPast && !reduceMotion ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.foamMuted)
            .frame(minHeight: Spacing.minTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(events.showsPast ? "Shown" : "Hidden")
    }

    @ViewBuilder
    private var pastEventRows: some View {
        switch events.past {
        case nil:
            SkeletonBlock(height: 56, cornerRadius: Radius.chip)
                .detailRow()
        case let past? where past.isEmpty:
            if events.pastFailed {
                ErrorBanner(message: "Couldn't load past plans.") { Task { await events.loadPast() } }
                    .detailRow()
            } else {
                Text("No past plans yet.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .detailRow()
            }
        case let past?:
            ForEach(past) { event in
                Button {
                    push(.event(eventId: event.id, crewId: event.groupId))
                } label: {
                    PastEventRow(event: event)
                }
                .buttonStyle(.plain)
                .detailRow(vertical: Spacing.xxs)
            }
        }
    }

    private func header(_ crew: Crew) -> some View {
        VStack(spacing: Spacing.m) {
            Text(crew.emoji)
                .font(.system(size: emojiSize))
                .frame(width: emojiCircle, height: emojiCircle)
                .background(Color.surfaceRaised, in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: Spacing.xs) {
                Text(crew.name)
                    .textStyle(.display)
                    .foregroundStyle(.foam)
                    .multilineTextAlignment(.center)
                AvatarStack(people: crew.sortedMembers.map(\.avatarItem), size: .s, maxVisible: 6)
            }
            inviteLayout {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Invite code")
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                        .textCase(.uppercase)
                    Text(crew.inviteCode)
                        .font(.system(.title3, design: .monospaced, weight: .semibold))
                        .tracking(3)
                        .foregroundStyle(.foam)
                        .contentTransition(reduceMotion ? .opacity : .numericText())
                }
                .padding(.horizontal, Spacing.m)
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 52, alignment: .leading)
                .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
                .contextMenu {
                    Button("Copy code", systemImage: "doc.on.doc") { UIPasteboard.general.string = crew.inviteCode }
                }
                .accessibilityElement(children: .combine)

                ShareLink(item: crew.inviteMessage) {
                    Label("Invite", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(FilledButtonStyle(fill: .foam, foreground: .stout))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.s)
        .padding(.bottom, Spacing.xs)
    }

    /// The invite code box sits beside the Invite button, or above it at accessibility sizes.
    private var inviteLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Spacing.xs))
    }

    @ViewBuilder
    private var competitionSection: some View {
        if let competition = model.competition {
            RouteLink(.leaderboard(competition)) {
                CompetitionCard(competition: competition, podium: model.podium)
            }
        } else {
            NextRoundCard()
        }
    }

    @ViewBuilder
    private var splitRows: some View {
        switch model.splits {
        case nil:
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: Spacing.s) {
                    SkeletonBlock(width: 56, height: 56, cornerRadius: Radius.chip)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        SkeletonBlock(width: 140)
                        SkeletonBlock(width: 100, height: 12)
                    }
                }
                .detailRow(vertical: Spacing.xxs)
            }
        case let splits? where splits.isEmpty:
            Text("No splits yet. Scored scans from the crew show up here.")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
                .detailRow()
        case let splits?:
            ForEach(splits) { scan in
                RouteLink(.scan(scan)) {
                    SplitRow(scan: scan, member: model.member(scan.userId), service: model.scans, scanZoom: scanZoom)
                }
                .detailRow(vertical: Spacing.xxs)
            }
        }
    }

    private func memberRow(_ member: CrewMember, crew: Crew) -> some View {
        HStack(spacing: Spacing.s) {
            Avatar(name: member.profile.displayName, color: member.profile.avatarColor, size: .s)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.userId == model.me ? "\(member.profile.displayName) (you)" : member.profile.displayName)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                Text("@\(member.profile.username)")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            Spacer(minLength: 0)
            if member.role == .owner {
                Text("Owner")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .padding(.horizontal, Spacing.xs)
                    .padding(.vertical, 3)
                    .overlay { Capsule().strokeBorder(.foamMuted, lineWidth: 1) }
            }
        }
        .padding(.vertical, Spacing.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityHint(model.isOwner && member.userId != model.me ? "Swipe left to remove from the crew" : "")
    }

    private func sectionHeader(_ title: String, trailing: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .textStyle(.title)
                .foregroundStyle(.foam)
            Spacer()
            if let trailing {
                Text(trailing)
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .monospacedDigit()
            }
        }
        .padding(.top, Spacing.s)
        .listRowInsets(EdgeInsets(top: 0, leading: Spacing.screen, bottom: 0, trailing: Spacing.screen))
        .textCase(nil)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let crew = model.crew, model.state == .loaded {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ShareLink(item: crew.inviteMessage) {
                        Label("Invite friends", systemImage: "square.and.arrow.up")
                    }
                    if model.isOwner {
                        Button("Prize and rounds", systemImage: "gift") {
                            isSettingsPresented = true
                        }
                        Button("New invite code", systemImage: "arrow.triangle.2.circlepath") {
                            isNewCodeConfirmationPresented = true
                        }
                    }
                    Divider()
                    Button("Leave crew", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        isLeaveConfirmationPresented = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Crew options")
                .disabled(model.isWorking)
            }
        }
    }

    private var leaveMessage: String {
        guard let crew = model.crew else { return "" }
        if crew.members.count <= 1 { return "You're the last member, so the crew and its rounds will be deleted." }
        if model.isOwner { return "Ownership passes to the member who's been here longest. You can rejoin with the invite code." }
        return "You can rejoin with the invite code."
    }
}

// MARK: Rows

/// A pushed row inside the plain `List` without the system disclosure chevron.
struct RouteLink<Content: View>: View {
    let route: CrewRoute
    @ViewBuilder let content: Content

    init(_ route: CrewRoute, @ViewBuilder content: () -> Content) {
        self.route = route
        self.content = content()
    }

    var body: some View {
        ZStack {
            NavigationLink(value: route) { EmptyView() }
                .opacity(0)
            content
        }
        // One VoiceOver element: the visible row's label with the hidden link's action, so the empty link
        // never shows up as an unlabeled stop of its own.
        .accessibilityElement(children: .combine)
    }
}

/// One recent split: thumbnail, who, where, when and the score.
struct SplitRow: View {
    let scan: Scan
    let member: CrewMember?
    let service: any ScanService
    let scanZoom: Namespace.ID

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: Spacing.s) {
            Color.surfaceRaised
                .frame(width: 56, height: 56)
                .overlay { RemoteScanPhoto(scan: scan, service: service, contentMode: .fill) }
                .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                .matchedTransitionSource(id: scan.id, in: scanZoom)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.xxs) {
                    if let member {
                        Avatar(name: member.profile.displayName, color: member.profile.avatarColor, size: .xs)
                    }
                    Text(member.map { CompetitionCopy.firstName($0.profile.displayName) } ?? "A former member")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                        .lineLimit(1)
                }
                // Bar · time on one line; at accessibility sizes the time drops under the bar.
                let placeLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: Spacing.xxs))
                placeLayout {
                    Text(scan.bar?.name ?? "Not at a bar")
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Text("·")
                    }
                    Text(scan.createdAt, format: .relative(presentation: .named))
                        .lineLimit(1)
                }
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
            }
            Spacer(minLength: 0)
            if let score = scan.score, let tier = scan.tier {
                ScoreBadge(score: score, tier: tier)
            }
        }
        .padding(.vertical, Spacing.xxs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// An ended round with its winner(s) and prize.
struct PastCompetitionRow: View {
    let past: PastCompetition

    var body: some View {
        HStack(spacing: Spacing.s) {
            if let winner = past.winners.first {
                Avatar(name: winner.displayName, color: winner.avatarColor, size: .m, showsWinnerRing: true)
            } else {
                Image(systemName: "trophy")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.foamMuted)
                    .frame(width: 44, height: 44)
                    .background(Color.surfaceRaised, in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(past.competition.title)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(2)
                Text(winnerLine)
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .lineLimit(2)
                Text("\(past.competition.prizeLabel) · \(past.competition.endsAt.formatted(.dateTime.day().month(.abbreviated)))")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.foamFaint)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.xxs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var winnerLine: String {
        guard !past.winners.isEmpty else { return "No counted splits, no winner" }
        let names = past.winners.map { CompetitionCopy.firstName($0.displayName) }.formatted(.list(type: .and))
        let average = CompetitionCopy.average(past.winners.first?.average)
        return past.winners.count == 1 ? "\(names) won · \(average) avg" : "\(names) tied · \(average) avg"
    }
}

private extension View {
    /// A full-width row on the stout background, without list chrome.
    func detailRow(vertical: CGFloat = Spacing.xs) -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: vertical, leading: Spacing.screen, bottom: vertical, trailing: Spacing.screen))
    }
}

#Preview("Crew") {
    @Previewable @Namespace var zoom
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        GroupDetailView(crewId: Crew.sample.id, initialCrew: nil, me: .sample, scanZoom: zoom, environment: environment)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}

#Preview("Between rounds") {
    @Previewable @Namespace var zoom
    let environment = AppEnvironment.mock(competitions: MockCompetitionService(current: nil, past: []))
    NavigationStack {
        GroupDetailView(crewId: Crew.quietSample.id, initialCrew: nil, me: .sample, scanZoom: zoom, environment: environment)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}
