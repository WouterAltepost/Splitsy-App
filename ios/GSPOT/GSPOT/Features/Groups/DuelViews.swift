import SwiftUI

/// The crew page's duels: challenge a crew mate; the best single split at a bar within 24 hours or 7 days wins.
/// One split is enough, so a duel is about pouring well, never about drinking more.
struct DuelsSection: View {
    let model: GroupDetailModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Duels")
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                Spacer()
                if !model.challengeable.isEmpty {
                    Button("Challenge", systemImage: "bolt.fill") { model.isChallengePresented = true }
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                        .frame(minHeight: Spacing.minTouchTarget)
                }
            }
            switch model.duels {
            case nil:
                SkeletonBlock(height: 84, cornerRadius: Radius.card)
                    .accessibilityLabel("Loading duels")
            case let duels? where duels.isEmpty:
                Text(model.challengeable.isEmpty
                     ? "Invite someone to the crew to start a duel."
                     : "Challenge a crew mate: the best single split at a bar within 24 hours or 7 days wins.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            case let duels?:
                VStack(spacing: Spacing.xs) {
                    ForEach(duels) { duel in
                        DuelRow(duel: duel, model: model)
                    }
                }
            }
        }
    }
}

private struct DuelRow: View {
    let duel: Duel
    let model: GroupDetailModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let phase = duel.phase(at: context.date)
            Card {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    HStack(spacing: Spacing.s) {
                        player(duel.challengerId, best: duel.challengerBest, phase: phase)
                        Text("vs")
                            .textStyle(.caption)
                            .foregroundStyle(.foamFaint)
                        player(duel.opponentId, best: duel.opponentBest, phase: phase)
                    }
                    status(phase)
                    actions(phase)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func name(_ userId: UUID) -> String {
        if userId == model.me { return "You" }
        return model.member(userId).map { CompetitionCopy.firstName($0.profile.displayName) } ?? "Former member"
    }

    private func player(_ userId: UUID, best: Int?, phase: Duel.Phase) -> some View {
        let member = model.member(userId)
        let isWinner = duel.winnerId == userId
        return HStack(spacing: Spacing.xs) {
            Avatar(
                name: member?.profile.displayName ?? "?",
                color: member?.profile.avatarColor ?? .taupe,
                photoPath: member?.profile.avatarPath,
                size: .s,
                showsWinnerRing: isWinner
            )
            VStack(alignment: .leading, spacing: 0) {
                Text(name(userId))
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(1)
                if phase == .running || phase == .ended {
                    Text(best.map(String.init) ?? "–")
                        .textStyle(.scoreSmall)
                        .foregroundStyle(isWinner ? Color.gold : Color.foamMuted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func status(_ phase: Duel.Phase) -> some View {
        switch phase {
        case .pending:
            Text(duel.opponentId == model.me
                 ? "\(name(duel.challengerId)) challenged you · \(duel.length.label)"
                 : "Waiting for \(name(duel.opponentId)) to accept · \(duel.length.label)")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
        case .running:
            if let endsAt = duel.endsAt {
                CountdownText(target: endsAt, prefix: "Ends in")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
        case .ended:
            Text(resultLine)
                .textStyle(.callout)
                .foregroundStyle(duel.winnerId == model.me ? Color.gold : Color.foamMuted)
        case .closed:
            EmptyView()
        }
    }

    private var resultLine: String {
        guard let winner = duel.winnerId else {
            return duel.challengerBest == nil && duel.opponentBest == nil ? "Ended without a split" : "A draw"
        }
        return winner == model.me ? "You won" : "\(name(winner)) won"
    }

    @ViewBuilder
    private func actions(_ phase: Duel.Phase) -> some View {
        if phase == .pending {
            let isWorking = model.workingDuel == duel.id
            if duel.opponentId == model.me {
                HStack(spacing: Spacing.s) {
                    PrimaryButton("Accept", isLoading: isWorking) { Task { await model.respond(to: duel, accept: true) } }
                    SecondaryButton("Decline") { Task { await model.respond(to: duel, accept: false) } }
                        .disabled(isWorking)
                }
            } else if duel.challengerId == model.me {
                SecondaryButton("Take back", isLoading: isWorking) { Task { await model.takeBack(duel) } }
            }
        }
    }
}

// MARK: - Challenge

@Observable @MainActor
final class ChallengeModel {
    var opponent: UUID?
    var length: DuelLength = .day
    private(set) var isSending = false
    private(set) var errorMessage: String?
    private(set) var didSend = false

    let crewId: UUID
    let members: [CrewMember]
    private let competitions: any CompetitionService

    init(crewId: UUID, members: [CrewMember], competitions: any CompetitionService) {
        self.crewId = crewId
        self.members = members
        self.competitions = competitions
        opponent = members.count == 1 ? members.first?.userId : nil
    }

    var canSend: Bool { opponent != nil && !isSending }

    func send() async {
        guard let opponent, canSend else { return }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        do {
            try await competitions.challenge(crewId: crewId, opponentId: opponent, length: length)
            didSend = true
        } catch {
            errorMessage = error.errorDescription
        }
    }
}

struct ChallengeSheet: View {
    @State var model: ChallengeModel
    let onSent: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    Text("Best single split at a bar wins. One good pour is all it takes; the clock starts when they accept.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)

                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Who")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .textCase(.uppercase)
                        ForEach(model.members) { member in
                            memberRow(member)
                        }
                    }

                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("How long")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .textCase(.uppercase)
                        Picker("How long", selection: $model.length) {
                            ForEach(DuelLength.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }

                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton("Send challenge", systemImage: "bolt.fill", isLoading: model.isSending) {
                    Task { await model.send() }
                }
                .disabled(!model.canSend)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.s)
                .background(Color.stout)
            }
            .screenBackground()
            .navigationTitle("Challenge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationBackground(Color.stout)
        .sensoryFeedback(Haptics.success, trigger: model.didSend) { _, sent in sent }
        .onChange(of: model.didSend) { _, sent in
            if sent { onSent() }
        }
    }

    private func memberRow(_ member: CrewMember) -> some View {
        let isSelected = model.opponent == member.userId
        return Button {
            withAnimation(Motion.quick) { model.opponent = member.userId }
        } label: {
            HStack(spacing: Spacing.s) {
                Avatar(name: member.profile.displayName, color: member.profile.avatarColor, photoPath: member.profile.avatarPath, size: .s)
                Text(member.profile.displayName)
                    .textStyle(.body)
                    .foregroundStyle(.foam)
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.foam : Color.foamFaint)
            }
            .padding(.horizontal, Spacing.s)
            .frame(minHeight: 56)
            .background(isSelected ? Color.surfaceRaised : Color.surface, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(Haptics.selection, trigger: isSelected) { _, selected in selected }
    }
}

#Preview("Challenge") {
    Color.stout.sheet(isPresented: .constant(true)) {
        ChallengeSheet(model: ChallengeModel(
            crewId: Crew.sample.id,
            members: Crew.sample.sortedMembers.filter { $0.userId != Profile.sample.id },
            competitions: MockCompetitionService()
        )) {}
    }
    .preferredColorScheme(.dark)
}
