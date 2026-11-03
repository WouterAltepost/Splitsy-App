import SwiftUI

/// The top of the crew page: the crew photo across the full width, fading into the page, with the name on it.
/// Without a photo the crew's emoji sits on a soft glow instead.
struct CrewHero: View {
    let crew: Crew
    var isSaving = false
    /// Owner only, and only while there's no photo: a quiet way to add one.
    var onAddPhoto: (() -> Void)?

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.displayScale) private var displayScale
    @ScaledMetric(relativeTo: .largeTitle) private var emojiSize: CGFloat = 64
    @State private var photo: UIImage?

    static let height: CGFloat = 300

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // The photo fills a fixed box as an overlay, so a wide image can never widen the page.
            Color.surface
                .frame(maxWidth: .infinity)
                .frame(height: Self.height)
                .overlay { background }
                .clipped()
                .overlay {
                    // Darkens toward the bottom so the name always reads, then melts into the page.
                    LinearGradient(
                        stops: [
                            .init(color: .stout.opacity(0.0), location: 0.25),
                            .init(color: .stout.opacity(0.55), location: 0.65),
                            .init(color: .stout, location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                if let onAddPhoto, crew.photoPath == nil {
                    Button(action: onAddPhoto) {
                        Label("Add a crew photo", systemImage: "camera.fill")
                            .textStyle(.caption)
                            .foregroundStyle(.foam)
                            .padding(.horizontal, Spacing.s)
                            .frame(minHeight: 32)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .frame(minHeight: Spacing.minTouchTarget)
                }
                Text(crew.name)
                    .textStyle(.display)
                    .foregroundStyle(.foam)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .shadow(color: .stout.opacity(0.6), radius: 8, y: 2)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Spacing.xs) {
                    AvatarStack(people: crew.sortedMembers.map(\.avatarItem), size: .xs, maxVisible: 5)
                    Text(crew.members.count == 1 ? "1 member" : "\(crew.members.count) members")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.s)
        }
        .overlay {
            if isSaving {
                ProgressView()
                    .tint(.foam)
                    .padding(Spacing.s)
                    .glassEffect(.regular, in: Circle())
            }
        }
        .task(id: crew.photoPath) { await loadPhoto() }
    }

    @ViewBuilder
    private var background: some View {
        if let photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .transition(.opacity)
        } else {
            ZStack {
                Color.surface
                RadialGradient(
                    colors: [Color.gold.opacity(0.18), .clear],
                    center: .init(x: 0.5, y: 0.55), startRadius: 0, endRadius: 220
                )
                Text(crew.emoji)
                    .font(.system(size: emojiSize))
                    .offset(y: 10)
            }
        }
    }

    private func loadPhoto() async {
        guard let path = crew.photoPath else {
            photo = nil
            return
        }
        let loaded = try? await environment.photos.image(
            bucket: .crewPhotos, path: path, maxPixelSize: 1200 * min(displayScale, 2) / 2
        )
        withAnimation(Motion.quick) { photo = loaded }
    }
}

/// A small square of the crew photo (or the emoji), for the Groups list.
struct CrewThumbnail: View {
    let crew: Crew
    var size: CGFloat = 52

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.displayScale) private var displayScale
    @State private var photo: UIImage?

    var body: some View {
        RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
            .fill(Color.surfaceRaised)
            .overlay {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    Text(crew.emoji).font(.system(size: size * 0.5))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .accessibilityHidden(true)
            .task(id: crew.photoPath) {
                guard let path = crew.photoPath else { photo = nil; return }
                photo = try? await environment.photos.image(bucket: .crewPhotos, path: path, maxPixelSize: size * displayScale * 2)
            }
    }
}

/// The running round on the crew page: name on the left, points on the right, splits under the name.
struct CrewLeaderboard: View {
    let competition: Competition
    let standings: [Standing]
    let me: UUID

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            header
            if competition.status() == .upcoming {
                Text("This round hasn't started yet.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            } else {
                VStack(spacing: Spacing.xxs) {
                    ForEach(standings) { standing in
                        NavigationLink(value: CrewRoute.memberScans(competition, standing)) {
                            CrewStandingRow(standing: standing, minNights: competition.minNights, isMe: standing.userId == me)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .animation(Motion.respecting(reduceMotion, Motion.standard), value: standings)
                if !standings.contains(where: \.hasScored) {
                    Text("No counted splits yet. Scored scans at a bar during the round count.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                }
            }
        }
    }

    private var header: some View {
        NavigationLink(value: CrewRoute.leaderboard(competition)) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Leaderboard")
                        .textStyle(.title)
                        .foregroundStyle(.foam)
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(subtitle(at: context.date))
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    Text(competition.title)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                }
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
                .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the full leaderboard with the rules")
    }

    private func subtitle(at now: Date) -> String {
        let target = competition.status(at: now) == .upcoming ? competition.startsAt : competition.endsAt
        let left = CompetitionCopy.timeLeft(until: target, from: now)
        let verb = competition.status(at: now) == .upcoming ? "Starts in" : "Ends in"
        return "\(verb) \(left) · \(competition.prizeLabel)"
    }
}

/// Rank, avatar, name and splits on the left; the round score on the right. Dimmed until qualified.
struct CrewStandingRow: View {
    let standing: Standing
    let minNights: Int
    let isMe: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text(standing.hasScored ? "\(standing.rank)" : "–")
                .textStyle(.scoreSmall)
                .foregroundStyle(standing.rank == 1 && standing.hasScored ? Color.gold : Color.foamMuted)
                .frame(minWidth: 22, alignment: .leading)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(standing.rank)))
            Avatar(
                name: standing.displayName, color: standing.avatarColor, photoPath: standing.avatarPath,
                size: .m, showsWinnerRing: standing.rank == 1 && standing.hasScored
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(isMe ? "\(standing.displayName) (you)" : standing.displayName)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(1)
                Text(detail)
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: Spacing.xs)
            VStack(alignment: .trailing, spacing: 0) {
                Text(CompetitionCopy.average(standing.average))
                    .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit())
                    .foregroundStyle(standing.hasScored ? Color.foam : Color.foamFaint)
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: standing.average ?? 0))
                Text("points")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
            }
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .background(isMe ? Color.surfaceRaised : Color.clear, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .opacity(standing.qualified || !standing.hasScored ? 1 : 0.7)
        .contentShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    /// "6 splits", plus how far from qualifying someone still is.
    private var detail: String {
        let splits = standing.splitCount == 1 ? "1 split" : "\(standing.splitCount) splits"
        guard standing.hasScored, !standing.qualified else { return splits }
        let missing = max(1, minNights - standing.nightsCounted)
        return "\(splits) · \(missing) more \(missing == 1 ? "night" : "nights") to qualify"
    }

    private var accessibilityText: String {
        let place = standing.hasScored ? "Place \(standing.rank), " : ""
        let points = standing.average == nil ? "no points yet" : "\(CompetitionCopy.average(standing.average)) points"
        return "\(place)\(standing.displayName), \(points), \(detail)"
    }
}

#Preview("Hero") {
    ScrollView {
        VStack(spacing: Spacing.l) {
            CrewHero(crew: Crew.sample, onAddPhoto: {})
            CrewLeaderboard(competition: .sample, standings: Standing.samples, me: Profile.sample.id)
                .padding(.horizontal, Spacing.screen)
        }
    }
    .ignoresSafeArea(edges: .top)
    .screenBackground()
    .previewEnvironment()
    .preferredColorScheme(.dark)
}
