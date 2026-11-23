import SwiftUI

/// Everyone on Splitsy, ranked by the month's total points (feedback round 7, Wouter 23 Nov 2026).
@Observable @MainActor
final class GlobalLeaderboardModel {
    enum State: Equatable {
        case loading
        case loaded([GlobalStanding])
        case failed(String)
    }

    private(set) var state: State = .loading
    var month: LeaderboardMonth = .current

    private let service: any CompetitionService

    init(service: any CompetitionService) {
        self.service = service
    }

    func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            state = .loaded(try await service.globalLeaderboard(month: month))
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load the leaderboard.")
        }
    }

    func show(_ month: LeaderboardMonth) async {
        guard month != self.month else { return }
        self.month = month
        state = .loading
        await load()
    }

    var rows: [GlobalStanding] {
        if case .loaded(let rows) = state { rows } else { [] }
    }

    var me: GlobalStanding? { rows.first(where: \.isMe) }
    /// The top 100 (your own row is added below them when you're further down).
    var top: [GlobalStanding] { rows.filter { $0.rank <= 100 } }
}

/// The Crews tab's way in: this month's board in one line.
struct GlobalLeaderboardCard: View {
    let model: GlobalLeaderboardModel
    let isHidden: Bool

    @ScaledMetric(relativeTo: .title) private var iconCircle: CGFloat = 52

    var body: some View {
        Card {
            HStack(spacing: Spacing.s) {
                Image(systemName: "trophy.fill")
                    .font(.title2)
                    .foregroundStyle(.gold)
                    .frame(width: iconCircle, height: iconCircle)
                    .background(Color.gold.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Splitsy leaderboard")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    Text(subtitle)
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.foamFaint)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var subtitle: String {
        let month = LeaderboardMonth.current.name()
        if isHidden { return "\(month) · You're hidden from it" }
        switch model.state {
        case .loading: return "Everyone on Splitsy, this month"
        case .failed: return "Everyone on Splitsy, this month"
        case .loaded:
            if let me = model.me {
                return "\(month) · You're #\(me.rank) with \(CompetitionCopy.points(me.points)) points"
            }
            return "\(month) · Everyone on Splitsy. Your scored splits put you on it."
        }
    }
}

struct GlobalLeaderboardView: View {
    let me: UUID
    let isHidden: Bool

    @State private var model: GlobalLeaderboardModel
    @State private var openPerson: PersonSummary?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(me: UUID, isHidden: Bool, service: any CompetitionService) {
        self.me = me
        self.isHidden = isHidden
        _model = State(initialValue: GlobalLeaderboardModel(service: service))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Picker("Month", selection: Binding(get: { model.month }, set: { month in Task { await model.show(month) } })) {
                    Text(LeaderboardMonth.current.title).tag(LeaderboardMonth.current)
                    Text(LeaderboardMonth.previous.title).tag(LeaderboardMonth.previous)
                }
                .pickerStyle(.segmented)

                content

                Text("Everyone on Splitsy, by points in \(model.month.name()): every scored split adds its score, at a bar or not. Points measure how well you split: one scan per pint, at most one scored split every 20 minutes. It starts again on the 1st.\(isHidden ? " You're hidden from it: switch it on in Settings." : " Rather not be on it? Switch it off in Settings.")")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.state)
        }
        .screenBackground()
        .navigationTitle("Splitsy leaderboard")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(item: $openPerson) { person in
            PersonProfileSheet(person: person, me: me)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            VStack(spacing: Spacing.xs) {
                SkeletonBlock(height: 220, cornerRadius: Radius.card)
                ForEach(0..<4, id: \.self) { _ in SkeletonBlock(height: 60, cornerRadius: Radius.chip) }
            }
            .accessibilityElement()
            .accessibilityLabel("Loading the leaderboard")
        case .failed(let message):
            ErrorBanner(message: message) { await model.load() }
        case .loaded(let rows) where rows.isEmpty:
            EmptyState(systemImage: "trophy", title: "No splits yet",
                       message: model.month == .current ? "The first scored split this month leads the board." : "Nobody scored a split that month.")
                .padding(.top, Spacing.l)
        case .loaded:
            let top = model.top
            Podium(competition: nil, standings: top.prefix(3).map(\.standing), me: me) { standing in
                select(standing.userId)
            }
            .padding(.top, Spacing.s)
            VStack(spacing: Spacing.xs) {
                ForEach(top.dropFirst(3)) { row in
                    Button { select(row.userId) } label: {
                        StandingRow(standing: row.standing, isMe: row.isMe)
                    }
                    .buttonStyle(.plain)
                }
                if let mine = model.me, mine.rank > 100 {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.foamFaint)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Spacing.xxs)
                        .accessibilityHidden(true)
                    Button { select(mine.userId) } label: {
                        StandingRow(standing: mine.standing, isMe: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func select(_ userId: UUID) {
        guard userId != me, let row = model.rows.first(where: { $0.userId == userId }) else { return }
        openPerson = row.person
    }
}

#Preview {
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        GlobalLeaderboardView(me: Profile.sample.id, isHidden: false, service: environment.competitions)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}
