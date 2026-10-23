import Foundation
import Observation

/// One crew's plans on the crew screen: upcoming (and, when opened, past) events, Going / Can't,
/// Realtime while the screen is open, and the reminder sync that follows every change.
@Observable @MainActor
final class CrewEventsModel {
    enum State: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var upcoming: [CrewEvent] = []
    /// `nil` until "Past events" is opened the first time.
    private(set) var past: [CrewEvent]?
    private(set) var pastFailed = false
    var showsPast = false {
        didSet {
            if showsPast, past == nil { Task { await loadPast() } }
        }
    }
    var form: EventFormRequest?
    var isPrimerPresented = false
    /// A failed RSVP, shown as an alert.
    var actionError: String?

    let crewId: UUID
    let me: UUID
    let events: any EventService
    let reminders: EventReminders
    private let sender: RSVPSender
    private var refreshTask: Task<Void, Never>?

    init(crewId: UUID, me: UUID, events: any EventService, reminders: EventReminders) {
        self.crewId = crewId
        self.me = me
        self.events = events
        self.reminders = reminders
        self.sender = RSVPSender(events: events, reminders: reminders, me: me)
    }

    // MARK: Loading

    func load() async {
        if state != .loaded { state = .loading }
        await refresh(showsErrors: true)
    }

    func refresh(showsErrors: Bool = false) async {
        do {
            let fresh = try await events.upcoming(crewId: crewId)
            // An answer still on its way keeps its optimistic version, so the highlight doesn't flick back.
            let current = Dictionary(upcoming.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            upcoming = fresh.map { event in
                sender.isSending(event.id) ? (current[event.id] ?? event) : event
            }
            state = .loaded
        } catch {
            if showsErrors, state != .loaded { state = .failed(error.errorDescription ?? "Couldn't load plans.") }
            return
        }
        if past != nil { await loadPast() }
        await reminders.sync(userId: me)
    }

    func loadPast() async {
        do {
            past = try await events.past(crewId: crewId)
            pastFailed = false
        } catch {
            pastFailed = true
            if past == nil { past = [] }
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

    /// Runs while the crew screen is visible. Resubscribes if the stream ends (network, subscribe failure).
    func followLive() async {
        while !Task.isCancelled {
            for await change in events.liveUpdates(crewId: crewId) {
                switch change {
                case .eventsChanged:
                    scheduleRefresh()
                case .rsvpChanged(let eventId):
                    // RSVP changes arrive for all your crews; only this crew's events matter here.
                    if upcoming.contains(where: { $0.id == eventId }) || (past ?? []).contains(where: { $0.id == eventId }) {
                        scheduleRefresh()
                    }
                }
            }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }

    // MARK: Actions

    func rsvp(_ status: RSVPStatus, to eventId: UUID) {
        guard let index = upcoming.firstIndex(where: { $0.id == eventId }) else { return }
        upcoming[index] = upcoming[index].settingRSVP(status, for: me)
        sender.send(status, eventId: eventId) { [weak self] in
            self?.isPrimerPresented = true
        } onFailure: { [weak self] message in
            self?.actionError = message
            Task { await self?.refresh() }
        }
    }

    func planNew() {
        form = EventFormRequest(mode: .create(crewId: crewId, bar: nil))
    }

    /// After the form saved: show it straight away, then line up the creator's reminder.
    func saved(_ event: CrewEvent) {
        form = nil
        upcoming.removeAll { $0.id == event.id }
        upcoming.append(event)
        upcoming.sort { $0.startsAt < $1.startsAt }
        Task { await afterOwnChange() }
    }

    /// The detail screen changed or deleted an event; the list catches up when it comes back into view.
    func afterOwnChange() async {
        await reminders.refreshAuthorization()
        if reminders.shouldShowPrimer {
            isPrimerPresented = true
        } else {
            await reminders.sync(userId: me)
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
}
