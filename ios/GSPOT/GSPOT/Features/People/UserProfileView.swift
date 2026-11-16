import SwiftUI

/// Someone else's profile (feedback round 5). Header with follow counts and the follow button; their splits, stats,
/// charts, bars and badges once you may see them, otherwise a locked card that explains how. Block and report sit
/// in the ⋯ menu.
struct UserProfileView: View {
    let scanZoom: Namespace.ID

    @State private var model: UserProfileModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment
    @State private var isPhotoReportPresented = false

    init(person: PersonSummary, me: UUID, scanZoom: Namespace.ID, environment: AppEnvironment) {
        self.scanZoom = scanZoom
        _model = State(initialValue: UserProfileModel(person: person, me: me, environment: environment))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                header
                content
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.l)
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.state)
        }
        .screenBackground()
        .navigationTitle(model.firstName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(isPresented: $isPhotoReportPresented) {
            ReportSheet(model: ReportModel(
                kind: .avatar, targetId: model.person.id, photoPath: model.person.avatarPath,
                moderation: environment.moderation, filter: environment.contentFilter
            ))
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .environment(\.profileSubject, .person(model.firstName))
        .confirmationDialog(
            model.profile?.followStatus == .pending ? "Take back your request?" : "Unfollow \(model.firstName)?",
            isPresented: $model.isUnfollowConfirmPresented,
            titleVisibility: .visible
        ) {
            Button(model.profile?.followStatus == .pending ? "Take back request" : "Unfollow", role: .destructive) {
                Task { await model.unfollow() }
            }
        } message: {
            if model.profile?.followStatus == .accepted {
                Text("You'll stop seeing \(model.firstName)'s splits, unless you share a crew.")
            }
        }
        .confirmationDialog("Block \(model.firstName)?", isPresented: $model.isBlockConfirmPresented, titleVisibility: .visible) {
            Button("Block", role: .destructive) { Task { await model.block() } }
        } message: {
            Text("You stop following each other, and they can't find or follow you. Crews you share stay as they are. They aren't told.")
        }
        .confirmationDialog("Report \(model.firstName)", isPresented: $model.isReportPresented, titleVisibility: .visible) {
            ForEach(UserReportReason.allCases) { reason in
                Button(reason.title) { Task { await model.report(reason) } }
            }
        } message: {
            Text("We look at every report. \(model.firstName) isn't told who reported them.")
        }
        .alert("That didn't work", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
        .sensoryFeedback(Haptics.error, trigger: model.actionError) { _, new in new != nil }
        .sensoryFeedback(Haptics.success, trigger: model.hasReported) { _, new in new }
        .sensoryFeedback(.selection, trigger: model.person.followStatus)
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: Spacing.m) {
            VStack(spacing: Spacing.s) {
                Avatar(name: model.person.displayName, color: model.person.avatarColor, photoPath: model.person.avatarPath, size: .xl)
                VStack(spacing: Spacing.xxs) {
                    Text(model.person.displayName)
                        .textStyle(.title)
                        .foregroundStyle(.foam)
                    HStack(spacing: Spacing.xs) {
                        Text("@\(model.person.username)")
                        if model.profile?.followsMe == .accepted {
                            Text("Follows you")
                                .textStyle(.caption)
                                .padding(.horizontal, Spacing.xs)
                                .padding(.vertical, 2)
                                .background(Color.surfaceRaised, in: Capsule())
                        }
                    }
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                }
                .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)

            FollowCounts(
                profile: model.profile,
                userId: model.person.id,
                name: model.firstName,
                isTappable: model.canView
            )

            if model.profile?.followsMe == .pending {
                requestCard
            }
            followButton
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var followButton: some View {
        if let profile = model.profile {
            Group {
                if profile.isBlocked {
                    SecondaryButton("Unblock", systemImage: "hand.raised.slash", isLoading: model.isWorking, action: model.followButtonTapped)
                } else {
                    switch profile.followStatus {
                    case .none:
                        PrimaryButton(
                            profile.followsMe == .accepted ? "Follow back" : "Follow",
                            systemImage: "person.badge.plus",
                            isLoading: model.isWorking,
                            action: model.followButtonTapped
                        )
                    case .pending:
                        SecondaryButton("Requested", systemImage: "clock", isLoading: model.isWorking, action: model.followButtonTapped)
                    case .accepted:
                        SecondaryButton("Following", systemImage: "checkmark", isLoading: model.isWorking, action: model.followButtonTapped)
                    case .me:
                        EmptyView()
                    }
                }
            }
            .transition(.opacity)
        } else if case .loading = model.state {
            SkeletonBlock(height: 52, cornerRadius: Radius.button)
        }
    }

    /// They asked to follow you: answer right here.
    private var requestCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("\(model.firstName) wants to follow you")
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                HStack(spacing: Spacing.s) {
                    PrimaryButton("Accept", isLoading: model.isWorking) { Task { await model.respond(accept: true) } }
                    SecondaryButton("Decline") { Task { await model.respond(accept: false) } }
                        .disabled(model.isWorking)
                }
            }
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            VStack(spacing: Spacing.m) {
                SkeletonBlock(height: 120, cornerRadius: Radius.card)
                SkeletonBlock(height: 220, cornerRadius: Radius.card)
            }
            .accessibilityElement()
            .accessibilityLabel("Loading \(model.firstName)'s profile")
        case .failed(let message):
            ErrorBanner(message: message) { await model.load() }
        case .loaded(let profile):
            if profile.isBlocked {
                locked(
                    systemImage: "hand.raised.fill",
                    title: "You blocked \(model.firstName)",
                    message: "Unblock to follow each other again."
                )
            } else if profile.canView {
                if let stats = model.stats { ProfileStatsCard(model: stats) }
                if let insights = model.insights { ProfileInsightsSection(model: insights) }
                if let badges = model.badges { BadgesCard(model: badges) }
                if let history = model.history { ScanHistoryGrid(model: history, namespace: scanZoom) }
            } else if profile.followStatus == .pending {
                locked(
                    systemImage: "clock.fill",
                    title: "Request sent",
                    message: "You'll see \(model.firstName)'s splits, stats and charts once they accept."
                )
            } else {
                locked(
                    systemImage: "lock.fill",
                    title: "Follow to see \(model.firstName)'s splits",
                    message: "Once they accept, you'll see their splits, stats and charts here."
                )
            }
        }
    }

    private func locked(systemImage: String, title: String, message: String) -> some View {
        Card {
            VStack(spacing: Spacing.s) {
                Image(systemName: systemImage)
                    .font(.title)
                    .foregroundStyle(.foamMuted)
                    .accessibilityHidden(true)
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                Text(message)
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.m)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if model.profile?.followsMe == .accepted {
                    Button("Remove follower", systemImage: "person.badge.minus") { Task { await model.removeFollower() } }
                }
                if model.hasReported {
                    Label("Reported. Thanks", systemImage: "checkmark")
                } else {
                    Button("Report…", systemImage: "flag") { model.isReportPresented = true }
                }
                if model.person.avatarPath != nil, !environment.contentFilter.hidesPhoto(model.person.avatarPath) {
                    Button("Report profile photo", systemImage: "photo.badge.exclamationmark") { isPhotoReportPresented = true }
                }
                if model.profile?.isBlocked == true {
                    Button("Unblock", systemImage: "hand.raised.slash") { Task { await model.unblock() } }
                } else {
                    Button("Block", systemImage: "hand.raised", role: .destructive) { model.isBlockConfirmPresented = true }
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("More")
            .disabled(model.profile == nil)
        }
    }
}

/// "12 Followers · 9 Following". Taps open the lists when you may see them.
struct FollowCounts: View {
    let profile: SocialProfile?
    let userId: UUID
    let name: String
    var isTappable = true

    var body: some View {
        HStack(spacing: Spacing.l) {
            count(profile?.followersCount, label: "Followers", list: .followers)
            Rectangle()
                .fill(.hairline)
                .frame(width: 1, height: 28)
                .accessibilityHidden(true)
            count(profile?.followingCount, label: "Following", list: .following)
        }
    }

    @ViewBuilder
    private func count(_ value: Int?, label: String, list: FollowList) -> some View {
        let content = VStack(spacing: 0) {
            Text(value.map(String.init) ?? "–")
                .textStyle(.headline)
                .foregroundStyle(.foam)
                .contentTransition(.numericText())
            Text(label)
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
        }
        .frame(minWidth: 72, minHeight: Spacing.minTouchTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)

        if isTappable, profile != nil {
            NavigationLink(value: PeopleRoute.list(list, userId: userId, name: name)) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }
}

#Preview("Following") {
    @Previewable @Namespace var zoom
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        UserProfileView(person: PersonSummary.samples[0], me: Profile.sample.id, scanZoom: zoom, environment: environment)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}

#Preview("Locked") {
    @Previewable @Namespace var zoom
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        UserProfileView(person: PersonSummary.samples[2], me: Profile.sample.id, scanZoom: zoom, environment: environment)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}
