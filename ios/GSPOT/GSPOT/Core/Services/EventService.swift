import Foundation
import Supabase

nonisolated enum EventServiceError: LocalizedError, Equatable {
    case network
    case notMember
    /// Not the creator, or the event was cancelled (no RSVPs on a cancelled event).
    case notAllowed
    case startsInPast
    /// A field failed a check (title, place or note length).
    case invalid
    case notFound
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .notMember: "You're no longer in this crew."
        case .notAllowed: "That's not possible anymore. The plan may have been cancelled or changed."
        case .startsInPast: "Pick a time in the future."
        case .invalid: "Check the title, place and note, then try again."
        case .notFound: "This plan was deleted."
        case .unknown(let message): message
        }
    }
}

/// Something changed in an open crew's plans: refetch.
nonisolated enum EventLiveEvent: Equatable, Sendable {
    /// An event was created, edited, cancelled or deleted.
    case eventsChanged
    /// Someone answered or changed their answer. Arrives for all your crews; ignore unknown ids.
    case rsvpChanged(eventId: UUID)
}

/// Nights out: create, edit, cancel, RSVP and live updates.
protocol EventService: AnyObject {
    /// Events that haven't passed yet (see `CrewEvent.upcomingGrace`), soonest first, cancelled ones included.
    func upcoming(crewId: UUID) async throws(EventServiceError) -> [CrewEvent]
    /// Events that have passed, newest first, at most 20.
    func past(crewId: UUID) async throws(EventServiceError) -> [CrewEvent]
    /// `nil` when it was deleted or you're no longer in the crew.
    func event(id: UUID) async throws(EventServiceError) -> CrewEvent?
    /// The creator is RSVP'd as going by a database trigger.
    func create(_ event: NewEvent) async throws(EventServiceError) -> CrewEvent
    func update(id: UUID, _ update: EventUpdate) async throws(EventServiceError) -> CrewEvent
    func cancel(id: UUID) async throws(EventServiceError) -> CrewEvent
    func delete(id: UUID) async throws(EventServiceError)
    /// Going or Can't for the signed-in user (upsert).
    func setRSVP(eventId: UUID, userId: UUID, status: RSVPStatus) async throws(EventServiceError)
    /// Every event across your crews that you're going to, not cancelled and not started, with crew names.
    func myGoingEvents(userId: UUID) async throws(EventServiceError) -> [CrewEvent]
    /// Realtime changes for an open crew. Cancelling the iterating task unsubscribes.
    func liveUpdates(crewId: UUID) -> AsyncStream<EventLiveEvent>
}

final class LiveEventService: EventService {
    private let client: SupabaseClient

    private static let eventSelect = "*, bars(*), event_rsvps(user_id, status, updated_at)"

    init(client: SupabaseClient) {
        self.client = client
    }

    func upcoming(crewId: UUID) async throws(EventServiceError) -> [CrewEvent] {
        do {
            return try await client.from("events")
                .select(Self.eventSelect)
                .eq("group_id", value: crewId)
                .gt("starts_at", value: Self.iso(.now.addingTimeInterval(-CrewEvent.upcomingGrace)))
                .order("starts_at")
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func past(crewId: UUID) async throws(EventServiceError) -> [CrewEvent] {
        do {
            return try await client.from("events")
                .select(Self.eventSelect)
                .eq("group_id", value: crewId)
                .lte("starts_at", value: Self.iso(.now.addingTimeInterval(-CrewEvent.upcomingGrace)))
                .order("starts_at", ascending: false)
                .limit(20)
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func event(id: UUID) async throws(EventServiceError) -> CrewEvent? {
        do {
            let rows: [CrewEvent] = try await client.from("events")
                .select(Self.eventSelect)
                .eq("id", value: id)
                .limit(1)
                .execute()
                .value
            return rows.first
        } catch {
            throw Self.map(error)
        }
    }

    func create(_ event: NewEvent) async throws(EventServiceError) -> CrewEvent {
        do {
            // The creator's RSVP comes from an after-insert trigger, which a `returning` embed wouldn't see yet.
            try await client.from("events").insert(event).execute()
        } catch {
            throw Self.map(error)
        }
        guard let created = try await self.event(id: event.id) else { throw .notFound }
        return created
    }

    func update(id: UUID, _ update: EventUpdate) async throws(EventServiceError) -> CrewEvent {
        try await updateRow(id: id, values: update)
    }

    func cancel(id: UUID) async throws(EventServiceError) -> CrewEvent {
        try await updateRow(id: id, values: CancelValues(cancelledAt: .now))
    }

    func delete(id: UUID) async throws(EventServiceError) {
        do {
            let rows: [IdRow] = try await client.from("events")
                .delete()
                .eq("id", value: id)
                .select("id")
                .execute()
                .value
            if rows.isEmpty { throw EventServiceError.notAllowed }
        } catch let error as EventServiceError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func setRSVP(eventId: UUID, userId: UUID, status: RSVPStatus) async throws(EventServiceError) {
        do {
            try await client.from("event_rsvps")
                .upsert(RSVPValues(eventId: eventId, userId: userId, status: status), onConflict: "event_id,user_id", returning: .minimal)
                .execute()
        } catch {
            throw Self.map(error)
        }
    }

    func myGoingEvents(userId: UUID) async throws(EventServiceError) -> [CrewEvent] {
        do {
            let rows: [GoingRow] = try await client.from("event_rsvps")
                .select("events!inner(*, bars(*), groups(name, emoji))")
                .eq("user_id", value: userId)
                .eq("status", value: RSVPStatus.going.rawValue)
                .gt("events.starts_at", value: Self.iso(.now))
                .is("events.cancelled_at", value: nil)
                .execute()
                .value
            return rows.map(\.event)
        } catch {
            throw Self.map(error)
        }
    }

    func liveUpdates(crewId: UUID) -> AsyncStream<EventLiveEvent> {
        let client = client
        let crewKey = crewId.uuidString.lowercased()

        return AsyncStream { continuation in
            let task = Task {
                // A fresh name per subscription, as in `LiveGroupService.liveUpdates`.
                let channel = client.channel("events-\(crewKey)-\(UUID().uuidString.prefix(8))")
                let events = channel.postgresChange(AnyAction.self, table: "events", filter: .eq("group_id", value: crewKey))
                // Deletes can't be filtered (API.md section 6): any deleted event means refetch.
                let eventDeletes = channel.postgresChange(DeleteAction.self, table: "events")
                // `event_rsvps` has no group_id; RLS already limits it to your crews.
                let rsvps = channel.postgresChange(AnyAction.self, table: "event_rsvps")

                do {
                    try await channel.subscribeWithError()
                } catch {
                    continuation.finish()
                    await client.removeChannel(channel)
                    return
                }

                await withDiscardingTaskGroup { group in
                    group.addTask {
                        for await _ in events {
                            continuation.yield(.eventsChanged)
                        }
                    }
                    group.addTask {
                        for await _ in eventDeletes {
                            continuation.yield(.eventsChanged)
                        }
                    }
                    group.addTask {
                        for await change in rsvps {
                            let record: [String: AnyJSON]
                            switch change {
                            case .insert(let insert): record = insert.record
                            case .update(let update): record = update.record
                            case .delete(let delete): record = delete.oldRecord
                            }
                            guard let id = record["event_id"]?.stringValue.flatMap(UUID.init(uuidString:)) else { continue }
                            continuation.yield(.rsvpChanged(eventId: id))
                        }
                    }
                }
                await client.removeChannel(channel)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Helpers

    /// RLS filters out a forbidden update without an error, so ask for the row back to tell.
    private func updateRow(id: UUID, values: some Encodable & Sendable) async throws(EventServiceError) -> CrewEvent {
        do {
            let rows: [CrewEvent] = try await client.from("events")
                .update(values)
                .eq("id", value: id)
                .select(Self.eventSelect)
                .execute()
                .value
            guard let row = rows.first else { throw EventServiceError.notAllowed }
            return row
        } catch let error as EventServiceError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct CancelValues: Encodable, Sendable {
        let cancelledAt: Date

        enum CodingKeys: String, CodingKey {
            case cancelledAt = "cancelled_at"
        }
    }

    private nonisolated struct RSVPValues: Encodable, Sendable {
        let eventId: UUID
        let userId: UUID
        let status: RSVPStatus

        enum CodingKeys: String, CodingKey {
            case eventId = "event_id"
            case userId = "user_id"
            case status
        }
    }

    private nonisolated struct IdRow: Decodable, Sendable {
        let id: UUID

        enum CodingKeys: String, CodingKey {
            case id
        }
    }

    private nonisolated struct GoingRow: Decodable, Sendable {
        let event: CrewEvent

        enum CodingKeys: String, CodingKey {
            case event = "events"
        }
    }

    private static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func map(_ error: any Error) -> EventServiceError {
        if error is URLError { return .network }
        if let postgrest = error as? PostgrestError {
            switch postgrest.message {
            case "starts_in_past": return .startsInPast
            case "not_a_member": return .notMember
            default:
                if let copy = ModerationCopy.message(for: postgrest.message) { return .unknown(copy) }
                if postgrest.code == "23514" { return .invalid }
                if postgrest.code == "42501" { return .notAllowed }
                return .unknown(postgrest.message)
            }
        }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests: events live in memory, so creating, RSVPing and cancelling behave like the real thing.
final class MockEventService: EventService {
    var events: [CrewEvent]
    var latency: Duration
    var failure: EventServiceError?

    init(events: [CrewEvent] = CrewEvent.samples + [.pastSample], latency: Duration = .milliseconds(400), failure: EventServiceError? = nil) {
        self.events = events
        self.latency = latency
        self.failure = failure
    }

    func upcoming(crewId: UUID) async throws(EventServiceError) -> [CrewEvent] {
        try await simulate()
        return events.filter { $0.groupId == crewId && !$0.isPast() }.sorted { $0.startsAt < $1.startsAt }
    }

    func past(crewId: UUID) async throws(EventServiceError) -> [CrewEvent] {
        try await simulate()
        return events.filter { $0.groupId == crewId && $0.isPast() }.sorted { $0.startsAt > $1.startsAt }
    }

    func event(id: UUID) async throws(EventServiceError) -> CrewEvent? {
        try await simulate()
        return events.first { $0.id == id }
    }

    func create(_ new: NewEvent) async throws(EventServiceError) -> CrewEvent {
        try await simulate()
        guard new.startsAt > .now.addingTimeInterval(-300) else { throw .startsInPast }
        let bar = new.barId.flatMap { id in Bar.samples.first { $0.id == id } }
        let event = CrewEvent(
            id: new.id, groupId: new.groupId, createdBy: Profile.sample.id, title: new.title, barId: new.barId,
            locationText: new.locationText, startsAt: new.startsAt, note: new.note, bar: bar,
            rsvps: [EventRSVP(userId: Profile.sample.id, status: .going, updatedAt: .now)]
        )
        events.append(event)
        return event
    }

    func update(id: UUID, _ update: EventUpdate) async throws(EventServiceError) -> CrewEvent {
        try await simulate()
        guard let index = events.firstIndex(where: { $0.id == id }) else { throw .notAllowed }
        events[index].title = update.title
        events[index].barId = update.barId
        events[index].bar = update.barId.flatMap { barId in Bar.samples.first { $0.id == barId } }
        events[index].locationText = update.locationText
        events[index].startsAt = update.startsAt
        events[index].note = update.note
        return events[index]
    }

    func cancel(id: UUID) async throws(EventServiceError) -> CrewEvent {
        try await simulate()
        guard let index = events.firstIndex(where: { $0.id == id }) else { throw .notAllowed }
        events[index].cancelledAt = .now
        return events[index]
    }

    func delete(id: UUID) async throws(EventServiceError) {
        try await simulate()
        events.removeAll { $0.id == id }
    }

    func setRSVP(eventId: UUID, userId: UUID, status: RSVPStatus) async throws(EventServiceError) {
        try await simulate()
        guard let index = events.firstIndex(where: { $0.id == eventId }), !events[index].isCancelled else { throw .notAllowed }
        events[index] = events[index].settingRSVP(status, for: userId)
    }

    func myGoingEvents(userId: UUID) async throws(EventServiceError) -> [CrewEvent] {
        try await simulate()
        return events.filter { !$0.isCancelled && $0.startsAt > .now && $0.status(of: userId) == .going }
    }

    func liveUpdates(crewId: UUID) -> AsyncStream<EventLiveEvent> {
        AsyncStream { _ in }
    }

    private func simulate() async throws(EventServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
