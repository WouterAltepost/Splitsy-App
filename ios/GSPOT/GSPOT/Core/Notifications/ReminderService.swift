import Foundation
import Observation
import UserNotifications

nonisolated enum ReminderAuthorization: Equatable, Sendable {
    case notDetermined
    case allowed
    case denied
}

/// Which crew and event a tapped reminder belongs to.
nonisolated struct EventLink: Hashable, Sendable {
    let crewId: UUID
    let eventId: UUID
}

/// One local notification: "Pints at The Tara in 1 hour", an hour before the start.
nonisolated struct Reminder: Hashable, Identifiable, Sendable {
    let eventId: UUID
    let crewId: UUID
    let fireDate: Date
    let title: String
    let body: String

    var id: String { Self.identifier(for: eventId) }

    /// How long before the start the reminder fires.
    static let lead: TimeInterval = 3600
    static let identifierPrefix = "event-"

    static func identifier(for eventId: UUID) -> String {
        identifierPrefix + eventId.uuidString.lowercased()
    }

    /// The reminders you should have for the events you're going to: not cancelled, and only when the
    /// reminder time is still ahead (an event 50 minutes away gets none, rather than one that fires at once).
    static func plan(for goingEvents: [CrewEvent], now: Date = .now) -> [Reminder] {
        goingEvents.compactMap { event in
            let fireDate = event.startsAt.addingTimeInterval(-lead)
            guard !event.isCancelled, fireDate > now else { return nil }
            return Reminder(
                eventId: event.id,
                crewId: event.groupId,
                fireDate: fireDate,
                title: title(for: event),
                body: body(for: event)
            )
        }
    }

    /// "Pints at The Tara in 1 hour", or "Pints with Thursday Club in 1 hour" without a place.
    static func title(for event: CrewEvent) -> String {
        if let place = event.place { return "\(event.title) at \(place) in 1 hour" }
        if let crew = event.crew { return "\(event.title) with \(crew.name) in 1 hour" }
        return "\(event.title) in 1 hour"
    }

    /// "🍺 Thursday Club · 20:00"
    static func body(for event: CrewEvent) -> String {
        let time = event.startsAt.formatted(date: .omitted, time: .shortened)
        guard let crew = event.crew else { return time }
        return "\(crew.emoji) \(crew.name) · \(time)"
    }
}

/// For a crew owner: "your custom round is over", at the round's end. Tapping it opens the crew, where the owner
/// sets new dates or keeps the leaderboard going.
nonisolated struct RoundEndNotice: Hashable, Identifiable, Sendable {
    let crewId: UUID
    let fireDate: Date
    let title: String
    let body: String

    var id: String { Self.identifierPrefix + crewId.uuidString.lowercased() }

    static let identifierPrefix = "round-end-"

    /// Owned crews whose custom round is running or waiting to start, ending in the future.
    static func plan(for crews: [Crew], me: UUID, now: Date = .now) -> [RoundEndNotice] {
        crews.compactMap { crew in
            guard crew.isOwner(me), crew.roundLength == .custom,
                  let round = crew.competitions.filter({ $0.roundKind == .custom && $0.endsAt > now }).min(by: { $0.endsAt < $1.endsAt })
            else { return nil }
            return RoundEndNotice(
                crewId: crew.id,
                fireDate: round.endsAt,
                title: "\(crew.emoji) \(crew.name): the round is over",
                body: "The winner is crowned. Set new dates, or keep the leaderboard going."
            )
        }
    }
}

/// Local notifications: event reminders, and the owner's custom-round-ended notice.
protocol ReminderService: AnyObject {
    func authorization() async -> ReminderAuthorization
    /// Shows the system prompt if the user hasn't answered yet.
    func requestAuthorization() async -> ReminderAuthorization
    /// Makes the pending event reminders exactly `reminders`: adds new ones, moves changed ones, removes the rest.
    func apply(_ reminders: [Reminder]) async
    /// Removes one event's reminder straight away (Can't, cancel, delete), before the next sync confirms it.
    func remove(eventId: UUID) async
    /// Removes every pending event reminder (sign out).
    func removeAll() async
    /// What's scheduled now, soonest first.
    func pending() async -> [Reminder]
    /// Makes the pending round-end notices exactly `notices`.
    func applyRoundEnds(_ notices: [RoundEndNotice]) async
    /// Called on the main actor when the user taps a reminder.
    var onOpen: ((EventLink) -> Void)? { get set }
    /// Called on the main actor when the user taps a round-end notice.
    var onOpenCrew: ((UUID) -> Void)? { get set }
}

final class LiveReminderService: NSObject, ReminderService, UNUserNotificationCenterDelegate {
    var onOpen: ((EventLink) -> Void)?
    var onOpenCrew: ((UUID) -> Void)?

    private var center: UNUserNotificationCenter { .current() }

    private nonisolated enum InfoKey {
        static let crewId = "crew_id"
        static let eventId = "event_id"
        static let kind = "kind"
        static let roundEnd = "round_end"
    }

    /// Becomes the notification delegate straight away, so a tap that launched the app isn't missed.
    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func authorization() async -> ReminderAuthorization {
        Self.authorization(from: await center.notificationSettings().authorizationStatus)
    }

    func requestAuthorization() async -> ReminderAuthorization {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        return await authorization()
    }

    func apply(_ reminders: [Reminder]) async {
        let pending = await pending()
        let wanted = Set(reminders.map(\.id))
        let stale = pending.map(\.id).filter { !wanted.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }

        let current = Dictionary(pending.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for reminder in reminders {
            if let existing = current[reminder.id], existing.title == reminder.title, existing.body == reminder.body,
               abs(existing.fireDate.timeIntervalSince(reminder.fireDate)) < 1 {
                continue
            }
            // Adding with the same identifier replaces the old request, which is how an edited time moves.
            try? await center.add(request(for: reminder))
        }
    }

    func remove(eventId: UUID) async {
        center.removePendingNotificationRequests(withIdentifiers: [Reminder.identifier(for: eventId)])
    }

    func removeAll() async {
        let ids = await pending().map(\.id)
        if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
        await applyRoundEnds([])
    }

    func applyRoundEnds(_ notices: [RoundEndNotice]) async {
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(RoundEndNotice.identifierPrefix) }
        let wanted = Set(notices.map(\.id))
        let stale = pending.map(\.identifier).filter { !wanted.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }

        let current = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        for notice in notices {
            if let existing = current[notice.id], existing.content.title == notice.title,
               let date = (existing.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(),
               abs(date.timeIntervalSince(notice.fireDate)) < 1 {
                continue
            }
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            content.userInfo = [InfoKey.crewId: notice.crewId.uuidString, InfoKey.kind: InfoKey.roundEnd]
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: notice.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: trigger))
        }
    }

    func pending() async -> [Reminder] {
        await center.pendingNotificationRequests()
            .compactMap(Self.reminder(from:))
            .sorted { $0.fireDate < $1.fireDate }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Shows the reminder as a banner even while the app is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if info[InfoKey.kind] as? String == InfoKey.roundEnd,
           let crewId = (info[InfoKey.crewId] as? String).flatMap(UUID.init(uuidString:)) {
            await MainActor.run { self.onOpenCrew?(crewId) }
            return
        }
        guard let crewId = (info[InfoKey.crewId] as? String).flatMap(UUID.init(uuidString:)),
              let eventId = (info[InfoKey.eventId] as? String).flatMap(UUID.init(uuidString:)) else { return }
        let link = EventLink(crewId: crewId, eventId: eventId)
        await MainActor.run { self.onOpen?(link) }
    }

    // MARK: Helpers

    private func request(for reminder: Reminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.userInfo = [
            InfoKey.crewId: reminder.crewId.uuidString,
            InfoKey.eventId: reminder.eventId.uuidString,
        ]
        // Calendar components, so the reminder keeps its wall-clock time if the phone changes time zone.
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
    }

    private static func reminder(from request: UNNotificationRequest) -> Reminder? {
        guard request.identifier.hasPrefix(Reminder.identifierPrefix),
              let trigger = request.trigger as? UNCalendarNotificationTrigger,
              let fireDate = trigger.nextTriggerDate() else { return nil }
        let info = request.content.userInfo
        guard let crewId = (info[InfoKey.crewId] as? String).flatMap(UUID.init(uuidString:)),
              let eventId = (info[InfoKey.eventId] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
        return Reminder(eventId: eventId, crewId: crewId, fireDate: fireDate, title: request.content.title, body: request.content.body)
    }

    private static func authorization(from status: UNAuthorizationStatus) -> ReminderAuthorization {
        switch status {
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .allowed
        }
    }
}

/// For previews and tests: remembers what would be scheduled.
final class MockReminderService: ReminderService {
    var status: ReminderAuthorization
    var scheduled: [Reminder] = []
    var roundEnds: [RoundEndNotice] = []
    var onOpen: ((EventLink) -> Void)?
    var onOpenCrew: ((UUID) -> Void)?

    init(status: ReminderAuthorization = .allowed) {
        self.status = status
    }

    func authorization() async -> ReminderAuthorization { status }

    func requestAuthorization() async -> ReminderAuthorization {
        if status == .notDetermined { status = .allowed }
        return status
    }

    func apply(_ reminders: [Reminder]) async { scheduled = reminders.sorted { $0.fireDate < $1.fireDate } }
    func remove(eventId: UUID) async { scheduled.removeAll { $0.eventId == eventId } }
    func removeAll() async { scheduled = [] }
    func pending() async -> [Reminder] { scheduled }
    func applyRoundEnds(_ notices: [RoundEndNotice]) async { roundEnds = notices }
}

/// Keeps the phone's event reminders in line with the server: which events you're going to, and when they start.
/// Synced when the app opens, after every RSVP or change you make, and when a crew's plans refresh,
/// so a time the creator edits moves everyone's reminder the next time their app looks.
@Observable @MainActor
final class EventReminders {
    private(set) var authorization: ReminderAuthorization = .notDetermined
    /// Set when a tapped reminder should open its event. The tab view consumes it.
    var openedEvent: EventLink?
    /// Set when a tapped round-end notice should open its crew. The tab view consumes it.
    var openedCrew: UUID?

    private let events: any EventService
    private let service: any ReminderService
    private let store: LocalStore
    private var isSyncing = false
    private var needsAnotherSync = false

    init(events: any EventService, service: any ReminderService, store: LocalStore) {
        self.events = events
        self.service = service
        self.store = store
        service.onOpen = { [weak self] link in self?.openedEvent = link }
        service.onOpenCrew = { [weak self] id in self?.openedCrew = id }
    }

    /// Before the first Going: explain reminders once, then ask.
    var shouldShowPrimer: Bool {
        authorization == .notDetermined && !store.hasSeenReminderPrimer
    }

    func refreshAuthorization() async {
        authorization = await service.authorization()
    }

    /// The primer's "Turn on reminders" (or a later tap on "Reminders are off").
    func requestPermission(userId: UUID) async {
        store.hasSeenReminderPrimer = true
        authorization = await service.requestAuthorization()
        await sync(userId: userId)
    }

    func primerDeclined() {
        store.hasSeenReminderPrimer = true
    }

    /// Fetches the events you're going to and reschedules. Calls that arrive mid-sync fold into one more pass.
    func sync(userId: UUID) async {
        guard !isSyncing else {
            needsAnotherSync = true
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        repeat {
            needsAnotherSync = false
            authorization = await service.authorization()
            guard authorization == .allowed else { return }
            // Offline: keep what's scheduled rather than wiping it.
            guard let going = try? await events.myGoingEvents(userId: userId) else { return }
            await service.apply(Reminder.plan(for: going))
        } while needsAnotherSync
    }

    /// Schedules "your custom round is over" for the custom rounds of crews you own. Only asks for permission
    /// when `asks` (right after the owner picked dates); otherwise it stays quiet without it.
    func syncRoundEnds(crews: [Crew], me: UUID, asks: Bool = false) async {
        authorization = await service.authorization()
        let notices = RoundEndNotice.plan(for: crews, me: me)
        if asks, authorization == .notDetermined {
            store.hasSeenReminderPrimer = true
            authorization = await service.requestAuthorization()
        }
        guard authorization == .allowed else { return }
        await service.applyRoundEnds(notices)
    }

    /// After the owner picked custom dates (new crew or settings): ask for permission if needed, then reschedule
    /// from a fresh crew list, since the notices cover all of your crews at once.
    func refreshRoundEnds(groups: any GroupService, me: UUID) async {
        guard let crews = try? await groups.myCrews() else { return }
        await syncRoundEnds(crews: crews, me: me, asks: true)
    }

    /// Can't, cancel or delete: drop the reminder now, then sync to be sure.
    func forget(eventId: UUID, userId: UUID) async {
        await service.remove(eventId: eventId)
        await sync(userId: userId)
    }

    /// Sign out: another account on this phone shouldn't get these reminders.
    func clearAll() async {
        await service.removeAll()
    }

    func pending() async -> [Reminder] {
        await service.pending()
    }
}
