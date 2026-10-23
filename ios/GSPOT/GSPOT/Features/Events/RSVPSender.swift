import Foundation

/// Sends Going / Can't and keeps reminders in line. Taps on one event go out one at a time and the last
/// tap wins, so toggling quickly never leaves the server on an older answer.
@MainActor
final class RSVPSender {
    private let events: any EventService
    private let reminders: EventReminders
    private let me: UUID
    /// The latest answer per event that still has to reach the server.
    private var wanted: [UUID: RSVPStatus] = [:]
    private var sending: Set<UUID> = []

    init(events: any EventService, reminders: EventReminders, me: UUID) {
        self.events = events
        self.reminders = reminders
        self.me = me
    }

    /// While true, a refetch shouldn't overwrite the optimistic answer on screen.
    func isSending(_ eventId: UUID) -> Bool {
        sending.contains(eventId)
    }

    /// `onPrimer` runs when this was the first Going and reminders haven't been explained yet.
    /// `onFailure` gets the message; the caller refetches to undo the optimistic change.
    func send(
        _ status: RSVPStatus,
        eventId: UUID,
        onPrimer: @escaping () -> Void,
        onFailure: @escaping (String) -> Void
    ) {
        wanted[eventId] = status
        guard !sending.contains(eventId) else { return }
        sending.insert(eventId)
        Task {
            var sent: RSVPStatus?
            while let status = wanted[eventId], status != sent {
                do {
                    try await events.setRSVP(eventId: eventId, userId: me, status: status)
                    sent = status
                } catch {
                    sending.remove(eventId)
                    wanted[eventId] = nil
                    onFailure((error as? LocalizedError)?.errorDescription ?? "Couldn't save your answer.")
                    return
                }
            }
            // Done before the reminder work below, so a tap during it starts a fresh send instead of getting lost.
            sending.remove(eventId)
            wanted[eventId] = nil
            guard let sent else { return }
            if sent == .going {
                await reminders.refreshAuthorization()
                if reminders.shouldShowPrimer {
                    onPrimer()
                } else {
                    await reminders.sync(userId: me)
                }
            } else {
                await reminders.forget(eventId: eventId, userId: me)
            }
        }
    }
}
