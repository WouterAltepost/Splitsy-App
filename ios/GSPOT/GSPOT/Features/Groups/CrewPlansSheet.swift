import SwiftUI

/// The crew's plans, behind a quiet calendar button so the crew page stays about the leaderboard.
struct CrewPlansSheet: View {
    let events: CrewEventsModel
    let members: [CrewMember]
    let me: UUID
    /// Closes the sheet and pushes the plan on the crew page's stack.
    let onOpen: (CrewEvent) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var events = events

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    content
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .animation(Motion.respecting(reduceMotion, Motion.standard), value: events.upcoming)
                .animation(Motion.respecting(reduceMotion, Motion.standard), value: events.showsPast)
            }
            .refreshable { await events.refresh(showsErrors: true) }
            .screenBackground()
            .navigationTitle("Plans")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                if !events.upcoming.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Plan a night", systemImage: "plus", action: events.planNew)
                    }
                }
            }
        }
        .presentationBackground(Color.stout)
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
    }

    @ViewBuilder
    private var content: some View {
        switch events.state {
        case .loading:
            SkeletonBlock(height: 150, cornerRadius: Radius.card)
                .accessibilityElement()
                .accessibilityLabel("Loading plans")
        case .failed(let message):
            ErrorBanner(message: message) { await events.load() }
        case .loaded:
            if events.upcoming.isEmpty {
                NoPlansCard(action: events.planNew)
            }
            ForEach(events.upcoming.filter { !environment.contentFilter.hiddenPlanIds.contains($0.id) }) { event in
                EventCard(
                    event: event,
                    members: members,
                    me: me,
                    onOpen: { onOpen(event) },
                    onRSVP: { events.rsvp($0, to: event.id) }
                )
            }
            pastToggle
            if events.showsPast {
                pastRows
            }
        }
    }

    private var pastToggle: some View {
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
    private var pastRows: some View {
        switch events.past {
        case nil:
            SkeletonBlock(height: 56, cornerRadius: Radius.chip)
        case let past? where past.isEmpty:
            if events.pastFailed {
                ErrorBanner(message: "Couldn't load past plans.") { await events.loadPast() }
            } else {
                Text("No past plans yet.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
        case let past?:
            ForEach(past) { event in
                Button { onOpen(event) } label: {
                    PastEventRow(event: event)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
