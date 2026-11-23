import SwiftUI

/// The people screens (feedback round 5), pushed on the Profile tab's stack or inside `PersonProfileSheet`.
enum PeopleRoute: Hashable {
    case person(PersonSummary)
    case list(FollowList, userId: UUID, name: String)
    case requests
    case find
}

extension View {
    /// Registers the people screens and scan details on a navigation stack without a typed path.
    func peopleDestinations(me: UUID, scanZoom: Namespace.ID, environment: AppEnvironment) -> some View {
        navigationDestination(for: PeopleRoute.self) { route in
            switch route {
            case .person(let person):
                UserProfileView(person: person, me: me, scanZoom: scanZoom, environment: environment)
            case .list(let list, let userId, let name):
                FollowListView(list: list, userId: userId, name: name, me: me, social: environment.social)
            case .requests:
                FollowRequestsView(social: environment.social)
            case .find:
                FindPeopleView(social: environment.social)
            }
        }
    }
}

/// Someone's profile in a sheet with its own navigation, for places whose stack can't push it (a crew's member page).
struct PersonProfileSheet: View {
    let person: PersonSummary
    let me: UUID

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Namespace private var scanZoom

    var body: some View {
        NavigationStack {
            UserProfileView(person: person, me: me, scanZoom: scanZoom, environment: environment)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
                .navigationDestination(for: Scan.self) { scan in
                    ScanDetailView(scan: scan, service: environment.scans)
                        .navigationTransition(.zoom(sourceID: scan.id, in: scanZoom))
                }
                .peopleDestinations(me: me, scanZoom: scanZoom, environment: environment)
        }
        .presentationBackground(Color.stout)
    }
}

/// One person in a list: photo, name and username, with an optional trailing control. Opens their profile, except
/// your own row (the Profile tab is yours).
struct PersonRow<Trailing: View>: View {
    let person: PersonSummary
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Spacing.s) {
            if person.followStatus == .me {
                label
            } else {
                NavigationLink(value: PeopleRoute.person(person)) { label }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
            }
            trailing
        }
        .frame(minHeight: Spacing.minTouchTarget + Spacing.s)
    }

    private var label: some View {
        HStack(spacing: Spacing.s) {
            Avatar(name: person.displayName, color: person.avatarColor, photoPath: person.avatarPath, size: .m)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.displayName)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(1)
                Text("@\(person.username)")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// The small follow control in a row: Follow (or Follow back), Requested or Following. Taps send or take back the
/// follow.
struct FollowPill: View {
    let status: FollowStatus
    let isWorking: Bool
    /// They follow you: "Follow back" instead of "Follow" (feedback round 7).
    var followsYou = false
    let action: () -> Void

    var body: some View {
        if status != .me {
            Button(action: action) {
                ZStack {
                    Text(title).opacity(isWorking ? 0 : 1)
                    if isWorking { ProgressView().controlSize(.small).tint(status == .none ? .stout : .foam) }
                }
                .textStyle(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(status == .none ? Color.stout : Color.foam)
                .padding(.horizontal, Spacing.s)
                .frame(minWidth: 96, minHeight: 34)
                .background(status == .none ? Color.foam : Color.surfaceRaised, in: Capsule())
                .frame(minHeight: Spacing.minTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
            .accessibilityLabel(accessibilityTitle)
        }
    }

    private var title: String {
        switch status {
        case .none: followsYou ? "Follow back" : "Follow"
        case .pending: "Requested"
        case .accepted: "Following"
        case .me: ""
        }
    }

    private var accessibilityTitle: String {
        switch status {
        case .none: followsYou ? "Follow back" : "Follow"
        case .pending: "Requested. Tap to take back the request"
        case .accepted: "Following. Tap to unfollow"
        case .me: ""
        }
    }
}

// MARK: - Find people

@Observable @MainActor
final class FindPeopleModel {
    enum State: Equatable {
        case idle
        case searching
        case loaded([PersonSummary])
        case failed(String)
    }

    var query = ""
    private(set) var state: State = .idle
    private(set) var working: Set<UUID> = []
    var actionError: String?

    private let social: any SocialService

    init(social: any SocialService) {
        self.social = social
    }

    /// Debounced by the view (`task(id: query)`).
    func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.trimmingCharacters(in: CharacterSet(charactersIn: "@")).count >= 2 else {
            state = .idle
            return
        }
        if case .loaded = state {} else { state = .searching }
        do {
            state = .loaded(try await social.search(q))
        } catch {
            state = .failed(error.errorDescription ?? "Search isn't working right now.")
        }
    }

    func toggleFollow(_ person: PersonSummary) async {
        guard !working.contains(person.id) else { return }
        working.insert(person.id)
        defer { working.remove(person.id) }
        do {
            let status: FollowStatus
            if person.followStatus == .none {
                status = try await social.follow(userId: person.id)
            } else {
                try await social.unfollow(userId: person.id)
                status = .none
            }
            if case .loaded(var people) = state, let index = people.firstIndex(where: { $0.id == person.id }) {
                people[index].followStatus = status
                state = .loaded(people)
            }
        } catch {
            actionError = error.errorDescription
        }
    }
}

/// Find anyone on Splitsy by username or name, and ask to follow them.
struct FindPeopleView: View {
    @State private var model: FindPeopleModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(social: any SocialService, initialQuery: String = "") {
        let model = FindPeopleModel(social: social)
        model.query = initialQuery
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.xs) {
                content
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.s)
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.state)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle("Find people")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Username or name")
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .task(id: model.query) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await model.search()
        }
        .alert("That didn't work", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            EmptyState(
                systemImage: "person.2",
                title: "Find your friends",
                message: "Search by username or name. They'll get a request, and once they accept you see their splits."
            )
            .padding(.top, Spacing.xl)
        case .searching:
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: Spacing.s) {
                    SkeletonBlock(width: 44, height: 44, cornerRadius: 22)
                    SkeletonBlock(width: 160)
                    Spacer()
                }
                .frame(minHeight: Spacing.minTouchTarget + Spacing.s)
            }
            .accessibilityElement()
            .accessibilityLabel("Searching")
        case .failed(let message):
            ErrorBanner(message: message) { await model.search() }
        case .loaded(let people) where people.isEmpty:
            EmptyState(systemImage: "magnifyingglass", title: "Nobody found", message: "Check the spelling, or ask them for their username.")
                .padding(.top, Spacing.xl)
        case .loaded(let people):
            ForEach(people) { person in
                PersonRow(person: person) {
                    FollowPill(status: person.followStatus, isWorking: model.working.contains(person.id)) {
                        Task { await model.toggleFollow(person) }
                    }
                }
            }
        }
    }
}

// MARK: - Follow requests

@Observable @MainActor
final class FollowRequestsModel {
    enum State: Equatable {
        case loading
        case loaded([PersonSummary])
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var working: Set<UUID> = []
    /// Accepted on this screen: the row stays, with "Follow back" (feedback round 7).
    private(set) var accepted: Set<UUID> = []
    var actionError: String?

    private let social: any SocialService

    init(social: any SocialService) {
        self.social = social
    }

    func load() async {
        do {
            // Rows accepted here stay until the screen closes.
            let kept: [PersonSummary] = if case .loaded(let people) = state { people.filter { accepted.contains($0.id) } } else { [] }
            let fresh = try await social.requests()
            state = .loaded(kept + fresh.filter { person in !kept.contains { $0.id == person.id } })
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load your requests.")
        }
    }

    func respond(to person: PersonSummary, accept: Bool) async {
        guard !working.contains(person.id) else { return }
        working.insert(person.id)
        defer { working.remove(person.id) }
        do {
            try await social.respond(to: person.id, accept: accept)
            if accept {
                accepted.insert(person.id)
            } else if case .loaded(let people) = state {
                state = .loaded(people.filter { $0.id != person.id })
            }
        } catch {
            actionError = error.errorDescription
        }
    }

    /// "Follow back" on an accepted row: still a request on their side (Wouter, 23 Nov 2026).
    func toggleFollow(_ person: PersonSummary) async {
        guard !working.contains(person.id) else { return }
        working.insert(person.id)
        defer { working.remove(person.id) }
        do {
            let status: FollowStatus
            if person.followStatus == .none {
                status = try await social.follow(userId: person.id)
            } else {
                try await social.unfollow(userId: person.id)
                status = .none
            }
            if case .loaded(var people) = state, let index = people.firstIndex(where: { $0.id == person.id }) {
                people[index].followStatus = status
                state = .loaded(people)
            }
        } catch {
            actionError = error.errorDescription
        }
    }
}

/// People who asked to follow you. Accepting lets them see your splits, stats and charts.
struct FollowRequestsView: View {
    @State private var model: FollowRequestsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(social: any SocialService) {
        _model = State(initialValue: FollowRequestsModel(social: social))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.xs) {
                content
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.state)
        }
        .screenBackground()
        .navigationTitle("Follow requests")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
        .alert("That didn't work", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
        .sensoryFeedback(Haptics.success, trigger: model.accepted)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ForEach(0..<3, id: \.self) { _ in SkeletonBlock(height: 56, cornerRadius: Radius.chip) }
                .accessibilityElement()
                .accessibilityLabel("Loading requests")
        case .failed(let message):
            ErrorBanner(message: message) { await model.load() }
        case .loaded(let people) where people.isEmpty:
            EmptyState(systemImage: "person.badge.clock", title: "No requests", message: "When someone asks to follow you, they show up here.")
                .padding(.top, Spacing.xl)
        case .loaded(let people):
            Text("Accepting lets them see your splits, stats and charts.")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Spacing.xs)
            ForEach(people) { person in
                PersonRow(person: person) {
                    let isWorking = model.working.contains(person.id)
                    if model.accepted.contains(person.id) {
                        FollowPill(status: person.followStatus, isWorking: isWorking, followsYou: true) {
                            Task { await model.toggleFollow(person) }
                        }
                    } else {
                    HStack(spacing: Spacing.xs) {
                        Button {
                            Task { await model.respond(to: person, accept: true) }
                        } label: {
                            ZStack {
                                Text("Accept").opacity(isWorking ? 0 : 1)
                                if isWorking { ProgressView().controlSize(.small).tint(.stout) }
                            }
                            .textStyle(.callout)
                            .fontWeight(.semibold)
                            .foregroundStyle(.stout)
                            .padding(.horizontal, Spacing.s)
                            .frame(minHeight: 34)
                            .background(Color.foam, in: Capsule())
                            .frame(minHeight: Spacing.minTouchTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button {
                            Task { await model.respond(to: person, accept: false) }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.foam)
                                .frame(width: 34, height: 34)
                                .background(Color.surfaceRaised, in: Circle())
                                .frame(width: Spacing.minTouchTarget, height: Spacing.minTouchTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Decline \(person.displayName)")
                    }
                    .disabled(isWorking)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
    }
}

// MARK: - Followers and following

@Observable @MainActor
final class FollowListModel {
    enum State: Equatable {
        case loading
        case loaded([PersonSummary])
        case failed(String)
    }

    let list: FollowList
    let userId: UUID
    let isMine: Bool
    private(set) var state: State = .loading
    private(set) var working: Set<UUID> = []
    var actionError: String?

    private let social: any SocialService

    init(list: FollowList, userId: UUID, me: UUID, social: any SocialService) {
        self.list = list
        self.userId = userId
        self.isMine = userId == me
        self.social = social
    }

    func load() async {
        do {
            state = .loaded(try await social.list(list, of: userId))
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load this list.")
        }
    }

    func toggleFollow(_ person: PersonSummary) async {
        await work(person.id) {
            let status: FollowStatus
            if person.followStatus == .none {
                status = try await self.social.follow(userId: person.id)
            } else {
                try await self.social.unfollow(userId: person.id)
                status = .none
            }
            self.change(person.id) { $0.followStatus = status }
        }
    }

    /// Your own followers list only.
    func remove(_ person: PersonSummary) async {
        await work(person.id) {
            try await self.social.removeFollower(person.id)
            if case .loaded(let people) = self.state { self.state = .loaded(people.filter { $0.id != person.id }) }
        }
    }

    private func change(_ id: UUID, _ edit: (inout PersonSummary) -> Void) {
        guard case .loaded(var people) = state, let index = people.firstIndex(where: { $0.id == id }) else { return }
        edit(&people[index])
        state = .loaded(people)
    }

    private func work(_ id: UUID, _ action: @escaping () async throws -> Void) async {
        guard !working.contains(id) else { return }
        working.insert(id)
        defer { working.remove(id) }
        do {
            try await action()
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? "Try again."
        }
    }
}

struct FollowListView: View {
    let name: String

    @State private var model: FollowListModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(list: FollowList, userId: UUID, name: String, me: UUID, social: any SocialService) {
        self.name = name
        _model = State(initialValue: FollowListModel(list: list, userId: userId, me: me, social: social))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.xs) {
                content
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.state)
        }
        .screenBackground()
        .navigationTitle(model.list.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
        .alert("That didn't work", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ForEach(0..<4, id: \.self) { _ in SkeletonBlock(height: 56, cornerRadius: Radius.chip) }
                .accessibilityElement()
                .accessibilityLabel("Loading")
        case .failed(let message):
            ErrorBanner(message: message) { await model.load() }
        case .loaded(let people) where people.isEmpty:
            EmptyState(systemImage: "person.2", title: emptyTitle, message: emptyMessage)
                .padding(.top, Spacing.xl)
        case .loaded(let people):
            ForEach(people) { person in
                PersonRow(person: person) {
                    if model.isMine && model.list == .followers {
                        // "Follow back" in the row itself (feedback round 7); removing them stays in the menu.
                        HStack(spacing: 0) {
                            FollowPill(status: person.followStatus, isWorking: model.working.contains(person.id), followsYou: true) {
                                Task { await model.toggleFollow(person) }
                            }
                            Menu {
                                Button("Remove follower", systemImage: "person.badge.minus", role: .destructive) {
                                    Task { await model.remove(person) }
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(.foam)
                                    .frame(width: 36, height: Spacing.minTouchTarget)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Options for \(person.displayName)")
                        }
                    } else {
                        FollowPill(status: person.followStatus, isWorking: model.working.contains(person.id)) {
                            Task { await model.toggleFollow(person) }
                        }
                    }
                }
            }
        }
    }

    private var emptyTitle: String {
        switch model.list {
        case .followers: model.isMine ? "No followers yet" : "\(name) has no followers yet"
        case .following: model.isMine ? "Not following anyone" : "\(name) follows nobody yet"
        }
    }

    private var emptyMessage: String {
        model.isMine
            ? "Find friends with the search on your profile."
            : "People show up here once their follow is accepted."
    }
}

#Preview("Find") {
    NavigationStack { FindPeopleView(social: MockSocialService()) }
        .previewEnvironment(.mockSignedIn())
        .preferredColorScheme(.dark)
}

#Preview("Requests") {
    NavigationStack { FollowRequestsView(social: MockSocialService()) }
        .previewEnvironment(.mockSignedIn())
        .preferredColorScheme(.dark)
}

#Preview("Followers") {
    NavigationStack {
        FollowListView(list: .followers, userId: Profile.sample.id, name: "Wouter", me: Profile.sample.id, social: MockSocialService())
    }
    .previewEnvironment(.mockSignedIn())
    .preferredColorScheme(.dark)
}
