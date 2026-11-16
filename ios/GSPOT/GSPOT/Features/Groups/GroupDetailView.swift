import PhotosUI
import SwiftUI
import UIKit

/// One crew, kept simple (feedback round 2): the crew photo with its name, the running round's leaderboard and
/// the crew's recent splits. Invite code, settings, duels, members and past rounds sit behind the i button;
/// plans behind a quiet calendar button.
struct GroupDetailView: View {
    let scanZoom: Namespace.ID
    /// Pushes onto the Groups tab's stack.
    let push: (CrewRoute) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment
    @State private var model: GroupDetailModel
    @State private var events: CrewEventsModel
    @State private var isInfoPresented = false
    @State private var isPlansPresented = false
    @State private var isRoundSettingsPresented = false
    @State private var isPhotoPickerPresented = false
    @State private var pickedPhoto: PhotosPickerItem?
    /// Shows the crew name in the bar once the hero has scrolled away.
    @State private var isPastHero = false
    /// Where to go after a sheet closes; pushing while a sheet is still up would be lost.
    @State private var pendingRoute: CrewRoute?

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
            photos: environment.photos,
            store: environment.store
        ))
    }

    var body: some View {
        @Bindable var model = model

        content
            .screenBackground()
            .navigationTitle(model.crew?.name ?? "Crew")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .task { await model.load() }
            .task { await model.followLive() }
            .task { await events.load() }
            .task { await events.followLive() }
            .refreshable {
                await model.refresh(showsErrors: true)
                await events.refresh(showsErrors: true)
            }
            .onChange(of: model.didLeave) { _, left in
                guard left else { return }
                isInfoPresented = false
                dismiss()
            }
            .sheet(isPresented: $isInfoPresented, onDismiss: pushPending) {
                CrewInfoSheet(model: model) { competition in
                    pendingRoute = .leaderboard(competition)
                    isInfoPresented = false
                }
            }
            .sheet(isPresented: $isPlansPresented, onDismiss: pushPending) {
                CrewPlansSheet(events: events, members: model.crew?.sortedMembers ?? [], me: model.me) { event in
                    pendingRoute = .event(eventId: event.id, crewId: event.groupId)
                    isPlansPresented = false
                }
            }
            .sheet(isPresented: $isRoundSettingsPresented) {
                if let crew = model.crew {
                    CrewSettingsSheet(model: {
                        let settings = CrewSettingsModel(crew: crew, current: model.competition, groups: model.groups)
                        settings.round.length = .custom
                        return settings
                    }()) {
                        isRoundSettingsPresented = false
                        model.settingsSaved()
                        Task { await environment.reminders.refreshRoundEnds(groups: model.groups, me: model.me) }
                    }
                }
            }
            .photosPicker(isPresented: $isPhotoPickerPresented, selection: $pickedPhoto, matching: .images)
            .onChange(of: pickedPhoto) { _, item in
                guard let item else { return }
                pickedPhoto = nil
                Task {
                    guard let image = await PickedPhoto.image(from: item) else {
                        model.actionError = PhotoServiceError.badImage.errorDescription
                        return
                    }
                    await model.setPhoto(image)
                }
            }
            .fullScreenCover(item: $model.celebration) { past in
                WinnerCelebrationView(past: past, me: model.me) { model.celebrationDismissed() }
            }
            .alert("Something went wrong", isPresented: Binding(
                get: { model.actionError != nil && !isInfoPresented },
                set: { if !$0 { model.actionError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.actionError ?? "")
            }
            .sensoryFeedback(Haptics.error, trigger: model.actionError) { _, new in new != nil }
    }

    private func pushPending() {
        guard let route = pendingRoute else { return }
        pendingRoute = nil
        push(route)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    SkeletonBlock(height: CrewHero.height, cornerRadius: 0)
                    VStack(spacing: Spacing.s) {
                        ForEach(0..<4, id: \.self) { _ in SkeletonBlock(height: 56, cornerRadius: Radius.chip) }
                    }
                    .padding(.horizontal, Spacing.screen)
                }
            }
            .ignoresSafeArea(edges: .top)
            .accessibilityElement()
            .accessibilityLabel("Loading crew")
        case .failed(let message):
            VStack {
                ErrorBanner(message: message) { await model.load() }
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
                page(crew)
            }
        }
    }

    private func page(_ crew: Crew) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                CrewHero(
                    crew: crew,
                    isSaving: model.isPhotoSaving,
                    onAddPhoto: model.isOwner ? { isPhotoPickerPresented = true } : nil
                )

                VStack(alignment: .leading, spacing: Spacing.l) {
                    if model.showsRoundChoice {
                        RoundChoiceCard(isKeeping: model.isKeepingOngoing) {
                            isRoundSettingsPresented = true
                        } onKeep: {
                            Task { await model.keepOngoing() }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if let duel = model.challengeForMe {
                        ChallengeBanner(
                            challenger: model.member(duel.challengerId),
                            length: duel.length
                        ) { isInfoPresented = true }
                    }

                    leaderboard

                    VStack(alignment: .leading, spacing: Spacing.s) {
                        Text("Recent splits")
                            .textStyle(.title)
                            .foregroundStyle(.foam)
                        splitRows
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.xl)
            }
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.splits)
        }
        .ignoresSafeArea(edges: .top)
        // The bar's blur would draw a band across the photo; it comes back once the photo has scrolled away.
        .scrollEdgeEffectHidden(!isPastHero, for: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > CrewHero.height - 80
        } action: { _, past in
            isPastHero = past
        }
    }

    @ViewBuilder
    private var leaderboard: some View {
        if let competition = model.competition {
            CrewLeaderboard(competition: competition, standings: model.standings, me: model.me)
        } else {
            NextRoundCard()
        }
    }

    @ViewBuilder
    private var splitRows: some View {
        // A split this user reported is gone at once, before the next refresh drops it on the server's side.
        switch model.splits?.filter({ !environment.contentFilter.hiddenScanIds.contains($0.id) }) {
        case nil:
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: Spacing.s) {
                    SkeletonBlock(width: 56, height: 56, cornerRadius: Radius.chip)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        SkeletonBlock(width: 140)
                        SkeletonBlock(width: 100, height: 12)
                    }
                }
            }
        case let splits? where splits.isEmpty:
            Text("No splits yet. Scored scans from the crew show up here.")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
        case let splits?:
            VStack(spacing: Spacing.xs) {
                ForEach(splits) { scan in
                    NavigationLink(value: CrewRoute.scan(scan)) {
                        SplitRow(scan: scan, member: model.member(scan.userId), service: model.scans, scanZoom: scanZoom)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Text(model.crew?.name ?? "")
                .textStyle(.headline)
                .foregroundStyle(.foam)
                .opacity(isPastHero ? 1 : 0)
                .animation(Motion.quick, value: isPastHero)
                .accessibilityHidden(!isPastHero)
        }
        if model.crew != nil, model.state == .loaded {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Plans", systemImage: "calendar") { isPlansPresented = true }
                Button("Crew info", systemImage: "info") { isInfoPresented = true }
            }
        }
    }
}

/// For the owner, once a custom round has ended: the leaderboard went on without an end; pick new dates or keep it.
private struct RoundChoiceCard: View {
    let isKeeping: Bool
    let onNewDates: () -> Void
    let onKeep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .top, spacing: Spacing.s) {
                Image(systemName: "flag.checkered")
                    .font(.title3)
                    .foregroundStyle(.gold)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Your custom round is over")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    Text("The winner is crowned and the leaderboard now runs without an end. Set new dates, or keep it going.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: Spacing.xs) {
                Button(action: onNewDates) {
                    Text("Set new dates").frame(maxWidth: .infinity)
                }
                .buttonStyle(FilledButtonStyle(fill: .foam, foreground: .stout))
                Button(action: onKeep) {
                    LoadingLabel(title: "Keep ongoing", systemImage: nil, isLoading: isKeeping, tint: .foam)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FilledButtonStyle(fill: .surfaceRaised, foreground: .foam))
                .allowsHitTesting(!isKeeping)
            }
        }
        .padding(Spacing.m)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Color.gold.opacity(0.4), lineWidth: 1)
        }
    }
}

/// A duel challenge waiting for your answer. The only duel item on the crew page itself.
private struct ChallengeBanner: View {
    let challenger: CrewMember?
    let length: DuelLength
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(.gold)
                    .accessibilityHidden(true)
                Text("\(challenger.map { CompetitionCopy.firstName($0.profile.displayName) } ?? "A crew mate") challenged you to a duel · \(length.label)")
                    .textStyle(.callout)
                    .foregroundStyle(.foam)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("View")
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
            }
            .padding(Spacing.s)
            .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                    .strokeBorder(Color.gold.opacity(0.4), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: Rows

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
                Text(past.competition.isOngoing ? "Ongoing leaderboard" : past.competition.title)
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
        let points = CompetitionCopy.pointsPhrase(past.winners.first?.points)
        return past.winners.count == 1 ? "\(names) won · \(points)" : "\(names) tied · \(points)"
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
