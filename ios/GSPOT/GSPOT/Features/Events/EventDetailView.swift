import MapKit
import SwiftUI
import UIKit

@Observable @MainActor
final class EventDetailModel {
    enum State: Equatable {
        case loading
        case loaded
        case failed(String)
        /// Deleted by the creator, or you left the crew.
        case gone
    }

    private(set) var state: State = .loading
    private(set) var event: CrewEvent?
    private(set) var crew: Crew?
    private(set) var isWorking = false
    /// What the busy pill says while `isWorking`.
    private(set) var workingLabel = "Working…"
    /// Set after deleting, so the view pops.
    private(set) var didDelete = false
    var form: EventFormRequest?
    var isCancelConfirmationPresented = false
    var isDeleteConfirmationPresented = false
    var isPrimerPresented = false
    var actionError: String?

    let eventId: UUID
    let crewId: UUID
    let me: UUID
    let events: any EventService
    let reminders: EventReminders
    private let groups: any GroupService
    private let sender: RSVPSender
    private var refreshTask: Task<Void, Never>?

    init(eventId: UUID, crewId: UUID, me: UUID, events: any EventService, groups: any GroupService, reminders: EventReminders) {
        self.eventId = eventId
        self.crewId = crewId
        self.me = me
        self.events = events
        self.groups = groups
        self.reminders = reminders
        self.sender = RSVPSender(events: events, reminders: reminders, me: me)
    }

    var summary: RSVPSummary? {
        guard let event, let crew else { return nil }
        return RSVPSummary(event: event, members: crew.sortedMembers)
    }

    var isCreator: Bool { event?.isCreator(me) ?? false }
    var myStatus: RSVPStatus? { event?.status(of: me) }

    /// Going, but this phone won't remind you.
    var remindersOff: Bool {
        myStatus == .going && reminders.authorization != .allowed && !(event?.isCancelled ?? true)
    }

    var canAnswer: Bool {
        guard let event else { return false }
        return !event.isCancelled && !event.isPast()
    }

    // MARK: Loading

    func load() async {
        if event == nil { state = .loading }
        await reminders.refreshAuthorization()
        await refresh(showsErrors: true)
    }

    func refresh(showsErrors: Bool = false) async {
        let event: CrewEvent?
        let crew: Crew?
        do {
            event = try await events.event(id: eventId)
            crew = try await groups.crew(id: crewId)
        } catch GroupServiceError.notMember {
            state = .gone
            return
        } catch {
            if showsErrors, self.event == nil {
                let message = (error as? LocalizedError)?.errorDescription
                state = .failed(message ?? "Couldn't load this plan.")
            }
            return
        }
        guard let event, let crew else {
            state = .gone
            return
        }
        if !sender.isSending(eventId) { self.event = event }
        self.crew = crew
        state = .loaded
    }

    func followLive() async {
        while !Task.isCancelled {
            for await change in events.liveUpdates(crewId: crewId) {
                switch change {
                case .eventsChanged:
                    scheduleRefresh()
                case .rsvpChanged(let id) where id == eventId:
                    scheduleRefresh()
                case .rsvpChanged:
                    continue
                }
            }
            if state == .gone { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    // MARK: Actions

    func rsvp(_ status: RSVPStatus) {
        guard let event else { return }
        self.event = event.settingRSVP(status, for: me)
        sender.send(status, eventId: eventId) { [weak self] in
            self?.isPrimerPresented = true
        } onFailure: { [weak self] message in
            self?.actionError = message
            Task { await self?.refresh() }
        }
    }

    func edit() {
        guard let event else { return }
        form = EventFormRequest(mode: .edit(event))
    }

    func saved(_ saved: CrewEvent) {
        form = nil
        event = saved
        Task { await reminders.sync(userId: me) }
    }

    func cancel() async {
        workingLabel = "Cancelling plan…"
        isWorking = true
        defer { isWorking = false }
        do {
            event = try await events.cancel(id: eventId)
            await reminders.forget(eventId: eventId, userId: me)
        } catch {
            actionError = error.errorDescription
        }
    }

    func delete() async {
        workingLabel = "Deleting plan…"
        isWorking = true
        defer { isWorking = false }
        do {
            try await events.delete(id: eventId)
            await reminders.forget(eventId: eventId, userId: me)
            didDelete = true
        } catch {
            actionError = error.errorDescription
        }
    }

    func turnOnReminders() async {
        if reminders.authorization == .notDetermined {
            await reminders.requestPermission(userId: me)
        }
    }

    func primerAllowed() {
        isPrimerPresented = false
        Task { await reminders.requestPermission(userId: me) }
    }

    func primerDeclined() {
        isPrimerPresented = false
        reminders.primerDeclined()
    }

    func openDirections() {
        guard let bar = event?.bar else { return }
        let item = MKMapItem(location: CLLocation(latitude: bar.lat, longitude: bar.lng), address: nil)
        item.name = bar.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }
}

/// One plan: when and where, your answer, and who's going, can't, or hasn't replied. Edit and Cancel for the creator.
struct EventDetailView: View {
    @State private var model: EventDetailModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppEnvironment.self) private var environment
    @State private var isReportPresented = false

    init(eventId: UUID, crewId: UUID, me: UUID, environment: AppEnvironment) {
        _model = State(initialValue: EventDetailModel(
            eventId: eventId, crewId: crewId, me: me,
            events: environment.events, groups: environment.groups, reminders: environment.reminders
        ))
    }

    var body: some View {
        @Bindable var model = model

        content
            .screenBackground()
            .navigationTitle(model.event?.title ?? "Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .busyOverlay(model.isWorking, label: model.workingLabel)
            .task { await model.load() }
            .task { await model.followLive() }
            .refreshable { await model.refresh(showsErrors: true) }
            .onChange(of: model.didDelete) { _, deleted in
                if deleted { dismiss() }
            }
            .sheet(isPresented: $isReportPresented) {
                if let event = model.event {
                    ReportSheet(model: ReportModel(
                        kind: .plan, targetId: event.id, moderation: environment.moderation, filter: environment.contentFilter
                    )) { dismiss() }
                }
            }
            .sheet(item: $model.form) { request in
                EventFormSheet(model: EventFormModel(mode: request.mode, service: model.events)) { saved in
                    model.saved(saved)
                }
            }
            .sheet(isPresented: $model.isPrimerPresented) {
                ReminderPrimerView(onAllow: model.primerAllowed, onNotNow: model.primerDeclined)
            }
            .alert("Something went wrong", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.actionError ?? "")
            }
            .sensoryFeedback(Haptics.error, trigger: model.actionError) { _, new in new != nil }
            .confirmationDialog("Cancel this plan?", isPresented: $model.isCancelConfirmationPresented, titleVisibility: .visible) {
                Button("Cancel plan", role: .destructive) { Task { await model.cancel() } }
                Button("Keep it", role: .cancel) {}
            } message: {
                Text("Everyone sees it as cancelled and their reminders are removed.")
            }
            .confirmationDialog("Delete this plan?", isPresented: $model.isDeleteConfirmationPresented, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await model.delete() } }
            } message: {
                Text("It disappears for the whole crew.")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            VStack(alignment: .leading, spacing: Spacing.m) {
                SkeletonBlock(width: 220, height: 34)
                SkeletonBlock(width: 160)
                SkeletonBlock(height: 52, cornerRadius: Radius.button)
                SkeletonBlock(height: 140, cornerRadius: Radius.card)
                Spacer()
            }
            .padding(Spacing.screen)
            .accessibilityElement()
            .accessibilityLabel("Loading plan")
        case .failed(let message):
            VStack {
                ErrorBanner(message: message) { await model.load() }
                Spacer()
            }
            .padding(Spacing.screen)
        case .gone:
            VStack(spacing: Spacing.l) {
                EmptyState(
                    systemImage: "calendar.badge.exclamationmark",
                    title: "This plan is gone",
                    message: "The creator deleted it, or you're no longer in this crew."
                )
                SecondaryButton("Back") { dismiss() }
                    .padding(.horizontal, Spacing.screen)
            }
            .frame(maxHeight: .infinity)
        case .loaded:
            if let event = model.event {
                details(event)
            }
        }
    }

    private func details(_ event: CrewEvent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header(event)

                if event.isCancelled {
                    Label("This plan was cancelled.", systemImage: "calendar.badge.minus")
                        .textStyle(.callout)
                        .foregroundStyle(.foam)
                        .padding(Spacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.ruby.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }

                if let note = event.note {
                    Card {
                        Label {
                            Text(note).textStyle(.body).foregroundStyle(.foam)
                        } icon: {
                            Image(systemName: "text.quote").foregroundStyle(.foamMuted)
                        }
                    }
                }

                if model.canAnswer {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        RSVPControl(status: model.myStatus, onChange: model.rsvp)
                        if model.remindersOff {
                            remindersOffLine
                        }
                    }
                }

                if let summary = model.summary {
                    rsvpSection("Going", members: summary.going, empty: "Nobody yet.")
                    rsvpSection("Can't", members: summary.declined, empty: "Nobody so far.")
                    rsvpSection("No reply", members: summary.noReply, empty: "Everyone answered.")
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.summary)
        }
    }

    private func header(_ event: CrewEvent) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .top, spacing: Spacing.s) {
                DateBadge(date: event.startsAt, isDimmed: event.isCancelled)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(event.title)
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                        .strikethrough(event.isCancelled, color: .foamMuted)
                    Text(event.startsAt.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                }
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.place ?? "Place to be decided")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        if let address = event.bar?.address {
                            Text(address).textStyle(.callout).foregroundStyle(.foamMuted)
                        }
                    }
                } icon: {
                    Image(systemName: event.bar == nil ? "mappin" : "mappin.circle.fill")
                        .foregroundStyle(.foamMuted)
                }
                if event.bar != nil, !event.isCancelled {
                    SecondaryButton("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill", action: model.openDirections)
                }
            }
        }
    }

    /// Text and button on one line; the button goes under the text at accessibility sizes.
    private var remindersOffLine: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.xs))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                Image(systemName: "bell.slash")
                    .foregroundStyle(.foamMuted)
                    .accessibilityHidden(true)
                Text("Reminders are off on this phone.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button(model.reminders.authorization == .denied ? "Settings" : "Turn on") {
                if model.reminders.authorization == .denied {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } else {
                    Task { await model.turnOnReminders() }
                }
            }
            .textStyle(.headline)
            .foregroundStyle(.foam)
            .frame(minHeight: Spacing.minTouchTarget)
        }
    }

    private func rsvpSection(_ title: String, members: [CrewMember], empty: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).textStyle(.title).foregroundStyle(.foam)
                Spacer()
                Text("\(members.count)")
                    .textStyle(.scoreSmall)
                    .foregroundStyle(.foamMuted)
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(members.count)))
            }
            if members.isEmpty {
                Text(empty).textStyle(.callout).foregroundStyle(.foamMuted)
            } else {
                ForEach(members) { member in
                    HStack(spacing: Spacing.s) {
                        Avatar(name: member.profile.displayName, color: member.profile.avatarColor, photoPath: member.profile.avatarPath, size: .s)
                        Text(member.userId == model.me ? "\(member.profile.displayName) (you)" : member.profile.displayName)
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Spacer(minLength: 0)
                        if model.event?.createdBy == member.userId {
                            Text("Planned it")
                                .textStyle(.caption)
                                .foregroundStyle(.foamMuted)
                        }
                    }
                    .frame(minHeight: Spacing.minTouchTarget)
                    .accessibilityElement(children: .combine)
                    .transition(.opacity)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let event = model.event, model.isCreator, model.state == .loaded {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if event.isCancelled {
                        Button("Delete plan", systemImage: "trash", role: .destructive) {
                            model.isDeleteConfirmationPresented = true
                        }
                    } else {
                        Button("Edit", systemImage: "pencil") { model.edit() }
                        Button("Cancel plan", systemImage: "calendar.badge.minus", role: .destructive) {
                            model.isCancelConfirmationPresented = true
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Plan options")
                .disabled(model.isWorking)
            }
        } else if model.event?.createdBy != nil, model.state == .loaded {
            // Someone else's plan: its text can be reported.
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Report this plan", systemImage: "flag") { isReportPresented = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Plan options")
            }
        }
    }
}

#Preview("Going") {
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        EventDetailView(eventId: CrewEvent.sample.id, crewId: Crew.sample.id, me: Profile.sample.id, environment: environment)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}

#Preview("Cancelled") {
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        EventDetailView(eventId: CrewEvent.cancelledSample.id, crewId: Crew.sample.id, me: Profile.sample.id, environment: environment)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}
