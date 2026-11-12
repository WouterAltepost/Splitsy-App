import Foundation

nonisolated enum RSVPStatus: String, Codable, Sendable {
    case going
    /// "Can't" in the UI.
    case declined
}

/// A row of `event_rsvps`, embedded in an event. "No reply" is a member without a row.
nonisolated struct EventRSVP: Codable, Hashable, Sendable {
    let userId: UUID
    var status: RSVPStatus
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case status
        case updatedAt = "updated_at"
    }
}

/// The crew's name and emoji, embedded for reminder text (`groups(name, emoji)`).
nonisolated struct EventCrewInfo: Codable, Hashable, Sendable {
    let name: String
    let emoji: String

    enum CodingKeys: String, CodingKey {
        case name
        case emoji
    }
}

/// A row of `events` ("a night out" in the UI), with its bar and RSVPs when the query embeds them.
nonisolated struct CrewEvent: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let groupId: UUID
    let createdBy: UUID?
    var title: String
    var barId: UUID?
    var locationText: String?
    var startsAt: Date
    var note: String?
    var cancelledAt: Date?
    let createdAt: Date
    var bar: Bar?
    var rsvps: [EventRSVP]
    /// Only filled by `EventService.myGoingEvents`.
    var crew: EventCrewInfo?

    /// An event stays under Upcoming (shown as "Now") until this long after it starts,
    /// so tonight's plan doesn't vanish at 20:01.
    static let upcomingGrace: TimeInterval = 3 * 3600

    enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case createdBy = "created_by"
        case title
        case barId = "bar_id"
        case locationText = "location_text"
        case startsAt = "starts_at"
        case note
        case cancelledAt = "cancelled_at"
        case createdAt = "created_at"
        case bar = "bars"
        case rsvps = "event_rsvps"
        case crew = "groups"
    }

    init(
        id: UUID,
        groupId: UUID,
        createdBy: UUID?,
        title: String = "Pints",
        barId: UUID? = nil,
        locationText: String? = nil,
        startsAt: Date,
        note: String? = nil,
        cancelledAt: Date? = nil,
        createdAt: Date = .now,
        bar: Bar? = nil,
        rsvps: [EventRSVP] = [],
        crew: EventCrewInfo? = nil
    ) {
        self.id = id
        self.groupId = groupId
        self.createdBy = createdBy
        self.title = title
        self.barId = barId ?? bar?.id
        self.locationText = locationText
        self.startsAt = startsAt
        self.note = note
        self.cancelledAt = cancelledAt
        self.createdAt = createdAt
        self.bar = bar
        self.rsvps = rsvps
        self.crew = crew
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        groupId = try container.decode(UUID.self, forKey: .groupId)
        createdBy = try container.decodeIfPresent(UUID.self, forKey: .createdBy)
        title = try container.decode(String.self, forKey: .title)
        barId = try container.decodeIfPresent(UUID.self, forKey: .barId)
        locationText = try container.decodeIfPresent(String.self, forKey: .locationText)
        startsAt = try container.decode(Date.self, forKey: .startsAt)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        cancelledAt = try container.decodeIfPresent(Date.self, forKey: .cancelledAt)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        bar = try container.decodeIfPresent(Bar.self, forKey: .bar)
        rsvps = try container.decodeIfPresent([EventRSVP].self, forKey: .rsvps) ?? []
        crew = try container.decodeIfPresent(EventCrewInfo.self, forKey: .crew)
    }

    var isCancelled: Bool { cancelledAt != nil }

    /// The bar's name or the free-text place; `nil` when neither was given.
    var place: String? {
        if let bar { return bar.name }
        if let locationText, !locationText.isEmpty { return locationText }
        return nil
    }

    func isCreator(_ userId: UUID) -> Bool { createdBy == userId }

    func isPast(at now: Date = .now) -> Bool {
        startsAt.addingTimeInterval(Self.upcomingGrace) <= now
    }

    /// Started, but still under Upcoming.
    func isHappening(at now: Date = .now) -> Bool {
        startsAt <= now && !isPast(at: now)
    }

    func status(of userId: UUID) -> RSVPStatus? {
        rsvps.first { $0.userId == userId }?.status
    }

    /// Sets (or adds) one person's RSVP, for optimistic updates.
    func settingRSVP(_ status: RSVPStatus, for userId: UUID, at now: Date = .now) -> CrewEvent {
        var copy = self
        if let index = copy.rsvps.firstIndex(where: { $0.userId == userId }) {
            copy.rsvps[index].status = status
            copy.rsvps[index].updatedAt = now
        } else {
            copy.rsvps.append(EventRSVP(userId: userId, status: status, updatedAt: now))
        }
        return copy
    }
}

/// Going / Can't / No reply for the crew's **current** members. RSVPs of people who left are ignored.
nonisolated struct RSVPSummary: Equatable, Sendable {
    let going: [CrewMember]
    let declined: [CrewMember]
    let noReply: [CrewMember]

    init(event: CrewEvent, members: [CrewMember]) {
        // Who answered first is shown first, so the stack doesn't reshuffle when someone changes their mind.
        let answered = event.rsvps.sorted { $0.updatedAt < $1.updatedAt }
        let byId = Dictionary(members.map { ($0.userId, $0) }, uniquingKeysWith: { first, _ in first })
        var going: [CrewMember] = []
        var declined: [CrewMember] = []
        for rsvp in answered {
            guard let member = byId[rsvp.userId] else { continue }
            switch rsvp.status {
            case .going: going.append(member)
            case .declined: declined.append(member)
            }
        }
        let replied = Set(event.rsvps.map(\.userId))
        self.going = going
        self.declined = declined
        self.noReply = members.filter { !replied.contains($0.userId) }
    }

    /// "4 going · 1 can't · 3 no reply"
    var line: String {
        "\(going.count) going · \(declined.count) can't · \(noReply.count) no reply"
    }
}

/// The insert payload for `events`. The id is made on the device, so the app can fetch the row
/// (with the creator's automatic RSVP) right after inserting.
nonisolated struct NewEvent: Encodable, Hashable, Sendable {
    let id: UUID
    let groupId: UUID
    let title: String
    let barId: UUID?
    let locationText: String?
    let startsAt: Date
    let note: String?

    enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case title
        case barId = "bar_id"
        case locationText = "location_text"
        case startsAt = "starts_at"
        case note
    }
}

/// The columns the creator can change. Sends explicit nulls, so switching from a bar to a free-text
/// place (or clearing the note) actually clears the old value.
nonisolated struct EventUpdate: Encodable, Hashable, Sendable {
    let title: String
    let barId: UUID?
    let locationText: String?
    let startsAt: Date
    let note: String?

    enum CodingKeys: String, CodingKey {
        case title
        case barId = "bar_id"
        case locationText = "location_text"
        case startsAt = "starts_at"
        case note
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(barId, forKey: .barId)
        try container.encode(locationText, forKey: .locationText)
        try container.encode(startsAt, forKey: .startsAt)
        try container.encode(note, forKey: .note)
    }
}

/// Display helpers for events.
nonisolated enum EventCopy {
    static let defaultTitle = "Pints"

    /// "Fri 23 Oct, 20:00"
    static func when(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    /// "Pints at The Tara", or just "Pints" without a place.
    static func headline(_ event: CrewEvent) -> String {
        guard let place = event.place else { return event.title }
        return "\(event.title) at \(place)"
    }
}

extension CrewEvent {
    /// Tonight at 20:00 at The Tara: Wouter (creator) and Sam going, Noor can't.
    static let sample = CrewEvent(
        id: UUID(uuidString: "E0E0E0E0-0000-4000-8000-000000000001")!,
        groupId: Crew.sample.id,
        createdBy: Profile.sample.id,
        startsAt: Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: .now.addingTimeInterval(86_400)) ?? .now,
        note: "Upstairs if it's busy.",
        bar: Bar.samples[0],
        rsvps: [
            EventRSVP(userId: Profile.crewSamples[0].id, status: .going, updatedAt: .now.addingTimeInterval(-7200)),
            EventRSVP(userId: Profile.crewSamples[1].id, status: .going, updatedAt: .now.addingTimeInterval(-3600)),
            EventRSVP(userId: Profile.crewSamples[2].id, status: .declined, updatedAt: .now.addingTimeInterval(-1800)),
        ]
    )

    /// Saturday at a free-text place, created by Sam; the signed-in user hasn't answered.
    static let otherPlaceSample = CrewEvent(
        id: UUID(uuidString: "E0E0E0E0-0000-4000-8000-000000000002")!,
        groupId: Crew.sample.id,
        createdBy: Profile.crewSamples[1].id,
        title: MarketingMode.pick("Birthday pints", marketing: "Sam's birthday"),
        locationText: "Sam's place, then the corner pub",
        startsAt: .now.addingTimeInterval(86_400 * 3),
        rsvps: [EventRSVP(userId: Profile.crewSamples[1].id, status: .going, updatedAt: .now.addingTimeInterval(-600))]
    )

    static let cancelledSample = CrewEvent(
        id: UUID(uuidString: "E0E0E0E0-0000-4000-8000-000000000003")!,
        groupId: Crew.sample.id,
        createdBy: Profile.sample.id,
        startsAt: .now.addingTimeInterval(86_400 * 5),
        cancelledAt: .now.addingTimeInterval(-300),
        bar: Bar.samples[1],
        rsvps: [EventRSVP(userId: Profile.sample.id, status: .going, updatedAt: .now.addingTimeInterval(-86_400))]
    )

    static let pastSample = CrewEvent(
        id: UUID(uuidString: "E0E0E0E0-0000-4000-8000-000000000004")!,
        groupId: Crew.sample.id,
        createdBy: Profile.crewSamples[2].id,
        startsAt: .now.addingTimeInterval(-86_400 * 6),
        bar: Bar.samples[3],
        rsvps: Profile.crewSamples.prefix(4).map { EventRSVP(userId: $0.id, status: .going, updatedAt: .now.addingTimeInterval(-86_400 * 7)) }
    )

    static let samples: [CrewEvent] = [.sample, .otherPlaceSample, .cancelledSample]
}
