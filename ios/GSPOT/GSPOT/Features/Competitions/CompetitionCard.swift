import SwiftUI

/// The crew's running round: status and countdown, prize and the top 3. Taps through to the leaderboard.
struct CompetitionCard: View {
    let competition: Competition
    let podium: [Standing]

    @ScaledMetric(relativeTo: .body) private var rankWidth: CGFloat = 20

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let status = competition.status(at: context.date)
            Card {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    // Chip and countdown share a line while they fit; the countdown drops under the chip otherwise.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Spacing.xs) {
                            statusChip(status)
                            Spacer(minLength: 0)
                            countdown(status)
                        }
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            statusChip(status)
                            countdown(status)
                        }
                    }

                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(competition.displayTitle)
                            .textStyle(.title)
                            .foregroundStyle(.foam)
                        Label(competition.prizeLabel, systemImage: "gift")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                            .symbolRenderingMode(.hierarchical)
                    }

                    Rectangle().fill(.hairline).frame(height: 1)

                    standingsPreview(status)

                    HStack {
                        Text("See leaderboard")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.foamMuted)
                    }
                    .accessibilityHidden(true)
                }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the leaderboard")
    }

    @ViewBuilder
    private func countdown(_ status: Competition.Status) -> some View {
        if competition.isOngoing, status == .active {
            Text("No end date")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
        } else {
            CountdownText(
            target: status == .upcoming ? competition.startsAt : competition.endsAt,
            prefix: status == .upcoming ? "Starts in" : "Ends in"
            )
            .textStyle(.scoreSmall)
            .foregroundStyle(.foam)
        }
    }

    private func statusChip(_ status: Competition.Status) -> some View {
        let (text, color): (String, Color) = switch status {
        case .upcoming: ("Upcoming", .foamMuted)
        case .active: ("Live", .moss)
        case .ended: ("Ended", .foamMuted)
        }
        return HStack(spacing: Spacing.xxs) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
        .textStyle(.caption)
        .foregroundStyle(color)
        .textCase(.uppercase)
    }

    @ViewBuilder
    private func standingsPreview(_ status: Competition.Status) -> some View {
        if status == .upcoming {
            Text("Starts \(competition.startsAt.formatted(.dateTime.weekday(.wide).hour().minute())). Every scored split counts from then on.")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
        } else if podium.isEmpty {
            Text("No counted splits yet. Every scored split counts.")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
        } else {
            VStack(spacing: Spacing.xs) {
                ForEach(podium) { standing in
                    HStack(spacing: Spacing.s) {
                        Text("\(standing.rank)")
                            .textStyle(.scoreSmall)
                            .foregroundStyle(standing.rank == 1 ? .gold : .foamMuted)
                            .frame(minWidth: rankWidth, alignment: .leading)
                        Avatar(name: standing.displayName, color: standing.avatarColor, photoPath: standing.avatarPath, size: .xs)
                        Text(standing.displayName)
                            .textStyle(.body)
                            .foregroundStyle(.foam)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Text(CompetitionCopy.points(standing.points))
                            .textStyle(.scoreSmall)
                            .foregroundStyle(.foam)
                            .accessibilityLabel(CompetitionCopy.pointsPhrase(standing.points))
                    }
                }
            }
        }
    }
}

/// Shown for the moment between rounds, before the server has started the next one.
struct NextRoundCard: View {
    var body: some View {
        Card {
            HStack(spacing: Spacing.s) {
                ProgressView().tint(.foamMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Starting the next round")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    Text("The leaderboard is back in a moment.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Spacing.m) {
            CompetitionCard(competition: .sample, podium: Array(Standing.samples.prefix(3)))
            CompetitionCard(competition: .sample, podium: [])
            NextRoundCard()
        }
        .padding(Spacing.screen)
    }
    .screenBackground()
    .preferredColorScheme(.dark)
}
