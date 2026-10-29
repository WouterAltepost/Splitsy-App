import SwiftUI

/// The crew's current competition: status and countdown, prize and the top 3. Taps through to the leaderboard.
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
                        Text(competition.title)
                            .textStyle(.title)
                            .foregroundStyle(.foam)
                        Label(competition.prizeText, systemImage: "gift")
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

    private func countdown(_ status: Competition.Status) -> some View {
        CountdownText(
            target: status == .upcoming ? competition.startsAt : competition.endsAt,
            prefix: status == .upcoming ? "Starts in" : "Ends in"
        )
        .textStyle(.scoreSmall)
        .foregroundStyle(.foam)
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
            Text("Starts \(competition.startsAt.formatted(.dateTime.weekday(.wide).hour().minute())). Scans at a bar count from then on.")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
        } else if podium.isEmpty {
            Text("No counted splits yet. Scans at a bar count.")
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
                        Avatar(name: standing.displayName, color: standing.avatarColor, size: .xs)
                        Text(standing.displayName)
                            .textStyle(.body)
                            .foregroundStyle(.foam)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Text(CompetitionCopy.average(standing.average))
                            .textStyle(.scoreSmall)
                            .foregroundStyle(.foam)
                            .accessibilityLabel(standing.average == nil ? "no average yet" : "average \(CompetitionCopy.average(standing.average))")
                    }
                    .opacity(standing.qualified ? 1 : 0.6)
                }
            }
        }
    }
}

/// Shown when the crew has no competition running.
struct StartCompetitionCard: View {
    let action: () -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label("No competition running", systemImage: "trophy")
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .symbolRenderingMode(.hierarchical)
                Text("Set a deadline and a prize, then see who splits the G best.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                SecondaryButton("Start a competition", systemImage: "plus", action: action)
            }
        }
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Spacing.m) {
            CompetitionCard(competition: .sample, podium: Array(Standing.samples.prefix(3)))
            CompetitionCard(competition: .sample, podium: [])
            StartCompetitionCard {}
        }
        .padding(Spacing.screen)
    }
    .screenBackground()
    .preferredColorScheme(.dark)
}
