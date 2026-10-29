import SwiftUI

/// A planned night on the crew screen: when, where, who's going, and your Going / Can't.
struct EventCard: View {
    let event: CrewEvent
    let members: [CrewMember]
    let me: UUID
    let onOpen: () -> Void
    let onRSVP: (RSVPStatus) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var summary: RSVPSummary { RSVPSummary(event: event, members: members) }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Button(action: onOpen) {
                    HStack(alignment: .top, spacing: Spacing.s) {
                        DateBadge(date: event.startsAt, isDimmed: event.isCancelled)
                        EventSummaryText(event: event)
                        Spacer(minLength: 0)
                        if event.isCancelled {
                            CancelledChip()
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.foamFaint)
                                .padding(.top, Spacing.xxs)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Shows who's going")

                HStack(spacing: Spacing.xs) {
                    if !summary.going.isEmpty {
                        AvatarStack(people: summary.going.map(\.avatarItem), size: .xs, maxVisible: 5)
                    }
                    Text(summary.line)
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                        .monospacedDigit()
                        .contentTransition(reduceMotion ? .opacity : .numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .animation(Motion.respecting(reduceMotion, Motion.quick), value: summary)

                if !event.isCancelled && !event.isPast() {
                    RSVPControl(status: event.status(of: me), onChange: onRSVP)
                }
            }
        }
        .opacity(event.isCancelled ? 0.6 : 1)
    }
}

/// Title, place and time, shared by the card and the past list.
struct EventSummaryText: View {
    let event: CrewEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(event.title)
                .textStyle(.headline)
                .foregroundStyle(.foam)
                .strikethrough(event.isCancelled, color: .foamMuted)
                .lineLimit(2)
            Label {
                Text(event.place ?? "Place to be decided").lineLimit(2)
            } icon: {
                Image(systemName: event.bar == nil ? "mappin" : "mappin.circle.fill")
            }
            .labelStyle(.titleAndIcon)
            .textStyle(.callout)
            .foregroundStyle(.foamMuted)
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(timeLine(at: context.date))
                    .textStyle(.callout)
                    .foregroundStyle(event.isHappening(at: context.date) && !event.isCancelled ? Color.moss : Color.foamMuted)
                    .lineLimit(2)
            }
        }
    }

    private func timeLine(at now: Date) -> String {
        let time = event.startsAt.formatted(date: .omitted, time: .shortened)
        if event.isCancelled { return "\(time) · Cancelled" }
        if event.isHappening(at: now) { return "\(time) · Now" }
        if event.isPast(at: now) { return time }
        return "\(time) · \(event.startsAt.formatted(.relative(presentation: .named)))"
    }
}

/// Weekday, day and month in a small tile.
struct DateBadge: View {
    let date: Date
    var isDimmed = false

    var body: some View {
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.weekday(.abbreviated)))
                .textStyle(.caption)
                .textCase(.uppercase)
                .foregroundStyle(isDimmed ? Color.foamMuted : Color.moss)
            Text(date.formatted(.dateTime.day()))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.foam)
            Text(date.formatted(.dateTime.month(.abbreviated)))
                .textStyle(.caption)
                .textCase(.uppercase)
                .foregroundStyle(.foamMuted)
        }
        .frame(minWidth: 52, minHeight: 60)
        .padding(.horizontal, Spacing.xxs)
        .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
    }
}

struct CancelledChip: View {
    var body: some View {
        Text("Cancelled")
            .textStyle(.caption)
            .foregroundStyle(.ruby)
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, 3)
            .overlay { Capsule().strokeBorder(Color.ruby.opacity(0.6), lineWidth: 1) }
    }
}

/// Going / Can't. The highlight slides between the two (a fade under Reduce Motion), with a selection haptic.
struct RSVPControl: View {
    let status: RSVPStatus?
    let onChange: (RSVPStatus) -> Void

    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Side by side; stacked at accessibility sizes, where the two labels no longer fit half a card each.
    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.xxs))
    }

    var body: some View {
        layout {
            option(.going, title: "Going", systemImage: "checkmark")
            option(.declined, title: "Can't", systemImage: "xmark")
        }
        .padding(Spacing.xxs)
        .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
        .animation(Motion.respecting(reduceMotion, Motion.quick), value: status)
        .sensoryFeedback(Haptics.rsvp, trigger: status) { old, new in old != new && new != nil }
    }

    private func option(_ value: RSVPStatus, title: String, systemImage: String) -> some View {
        let isSelected = status == value
        return Button {
            if !isSelected { onChange(value) }
        } label: {
            Label(title, systemImage: isSelected ? "\(systemImage).circle.fill" : systemImage)
                .textStyle(.headline)
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .foregroundStyle(isSelected ? (value == .going ? Color.stout : Color.foam) : Color.foamMuted)
                .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                            .fill(value == .going ? Color.moss : Color.foamFaint.opacity(0.45))
                            .modifier(SlidingHighlight(namespace: highlight, isEnabled: !reduceMotion))
                            .transition(.opacity)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value == .going ? "Going" : "Can't make it")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SlidingHighlight: ViewModifier {
    let namespace: Namespace.ID
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.matchedGeometryEffect(id: "rsvp-highlight", in: namespace)
        } else {
            content
        }
    }
}

/// The crew's empty state for plans.
struct NoPlansCard: View {
    let action: () -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .top, spacing: Spacing.s) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.title2)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.foamMuted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("No plans yet")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Text("Pick a bar and a time; the crew says Going or Can't.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                }
                SecondaryButton("Plan a night", systemImage: "plus", action: action)
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                            .strokeBorder(.hairline, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
            }
        }
    }
}

/// A plan that has passed, in the collapsed list.
struct PastEventRow: View {
    let event: CrewEvent

    var body: some View {
        HStack(spacing: Spacing.s) {
            DateBadge(date: event.startsAt, isDimmed: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .strikethrough(event.isCancelled, color: .foamMuted)
                    .lineLimit(1)
                Text(event.place ?? "No place set")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .lineLimit(1)
                Text(event.isCancelled ? "Cancelled" : "\(event.rsvps.filter { $0.status == .going }.count) said Going")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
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
}

#Preview("Cards") {
    @Previewable @State var event = CrewEvent.sample
    ScrollView {
        VStack(spacing: Spacing.s) {
            EventCard(event: event, members: Crew.sample.members, me: Profile.sample.id, onOpen: {}) { status in
                event = event.settingRSVP(status, for: Profile.sample.id)
            }
            EventCard(event: .otherPlaceSample, members: Crew.sample.members, me: Profile.sample.id, onOpen: {}) { _ in }
            EventCard(event: .cancelledSample, members: Crew.sample.members, me: Profile.sample.id, onOpen: {}) { _ in }
        }
        .padding(Spacing.screen)
    }
    .screenBackground()
    .preferredColorScheme(.dark)
}
