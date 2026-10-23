import Foundation
import Testing
@testable import GSPOT

@MainActor
struct EventDefaultTimeTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func midweekPicksTheComingFriday() {
        // Wednesday 21 Oct 2026, 12:00 → Friday 23 Oct 20:00.
        #expect(EventFormModel.defaultStart(after: date(2026, 10, 21, 12), calendar: calendar) == date(2026, 10, 23, 20))
    }

    @Test func fridayAfternoonPicksTonight() {
        #expect(EventFormModel.defaultStart(after: date(2026, 10, 23, 15), calendar: calendar) == date(2026, 10, 23, 20))
    }

    @Test func lessThanAnHourBeforePicksNextWeek() {
        #expect(EventFormModel.defaultStart(after: date(2026, 10, 23, 19, 30), calendar: calendar) == date(2026, 10, 30, 20))
        #expect(EventFormModel.defaultStart(after: date(2026, 10, 23, 22), calendar: calendar) == date(2026, 10, 30, 20))
    }
}

@MainActor
struct RSVPSummaryTests {
    @Test func splitsCurrentMembersIntoThreeGroups() {
        let summary = RSVPSummary(event: .sample, members: Crew.sample.members)
        #expect(summary.going.map(\.userId) == [Profile.crewSamples[0].id, Profile.crewSamples[1].id])
        #expect(summary.declined.map(\.userId) == [Profile.crewSamples[2].id])
        #expect(summary.noReply.count == Crew.sample.members.count - 3)
        #expect(summary.line == "2 going · 1 can't · 2 no reply")
    }

    @Test func ignoresPeopleWhoLeftTheCrew() {
        let stayed = Crew.sample.members.filter { $0.userId != Profile.crewSamples[1].id }
        let summary = RSVPSummary(event: .sample, members: stayed)
        #expect(summary.going.map(\.userId) == [Profile.crewSamples[0].id])
        #expect(!summary.noReply.contains { $0.userId == Profile.crewSamples[1].id })
    }

    @Test func changingYourAnswerMovesYou() {
        let me = Profile.crewSamples[2].id
        let event = CrewEvent.sample.settingRSVP(.going, for: me)
        let summary = RSVPSummary(event: event, members: Crew.sample.members)
        #expect(summary.going.contains { $0.userId == me })
        #expect(summary.declined.isEmpty)
        #expect(event.rsvps.count == CrewEvent.sample.rsvps.count)
    }
}

@MainActor
struct ReminderPlanTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(startsIn seconds: TimeInterval, cancelled: Bool = false, bar: Bar? = Bar.samples[0]) -> CrewEvent {
        CrewEvent(
            id: UUID(), groupId: Crew.sample.id, createdBy: Profile.sample.id,
            startsAt: now.addingTimeInterval(seconds), cancelledAt: cancelled ? now : nil, bar: bar,
            crew: EventCrewInfo(name: "Thursday Club", emoji: "🍺")
        )
    }

    @Test func remindsOneHourBefore() throws {
        let plan = Reminder.plan(for: [event(startsIn: 3 * 3600)], now: now)
        let reminder = try #require(plan.first)
        #expect(reminder.fireDate == now.addingTimeInterval(2 * 3600))
        #expect(reminder.title == "Pints at The Tara in 1 hour")
        #expect(reminder.body.hasPrefix("🍺 Thursday Club · "))
    }

    @Test func sixtyOneMinutesAheadStillGetsOne() {
        #expect(Reminder.plan(for: [event(startsIn: 61 * 60)], now: now).count == 1)
    }

    @Test func lessThanAnHourAheadGetsNone() {
        #expect(Reminder.plan(for: [event(startsIn: 50 * 60)], now: now).isEmpty)
    }

    @Test func cancelledGetsNone() {
        #expect(Reminder.plan(for: [event(startsIn: 5 * 3600, cancelled: true)], now: now).isEmpty)
    }

    @Test func withoutAPlaceNamesTheCrew() throws {
        let reminder = try #require(Reminder.plan(for: [event(startsIn: 5 * 3600, bar: nil)], now: now).first)
        #expect(reminder.title == "Pints with Thursday Club in 1 hour")
    }

    @Test func identifierIsStablePerEvent() {
        let id = UUID()
        #expect(Reminder.identifier(for: id) == "event-\(id.uuidString.lowercased())")
    }
}

@MainActor
struct EventTimingTests {
    @Test func staysUpcomingForThreeHoursAfterTheStart() {
        let now = Date.now
        let started = CrewEvent(id: UUID(), groupId: Crew.sample.id, createdBy: nil, startsAt: now.addingTimeInterval(-3600))
        #expect(started.isHappening(at: now))
        #expect(!started.isPast(at: now))
        let over = CrewEvent(id: UUID(), groupId: Crew.sample.id, createdBy: nil, startsAt: now.addingTimeInterval(-4 * 3600))
        #expect(over.isPast(at: now))
        #expect(!over.isHappening(at: now))
    }

    @Test func formRejectsAPastTime() {
        let model = EventFormModel(mode: .create(crewId: Crew.sample.id, bar: Bar.samples[0]), service: MockEventService())
        #expect(model.dateProblem() == nil)
        model.startsAt = .now.addingTimeInterval(-60)
        #expect(model.dateProblem() != nil)
        #expect(!model.canSave)
    }

    @Test func formNeedsABarInKnownBarMode() {
        let model = EventFormModel(mode: .create(crewId: Crew.sample.id, bar: nil), service: MockEventService())
        #expect(model.barProblem != nil)
        model.placeKind = .otherPlace
        #expect(model.barProblem == nil)
        #expect(model.canSave)
    }

    @Test func editingAStartedPlanWithoutMovingItIsAllowed() {
        var started = CrewEvent.sample
        started.startsAt = .now.addingTimeInterval(-1800)
        let model = EventFormModel(mode: .edit(started), service: MockEventService())
        model.note = "We moved upstairs"
        #expect(model.dateProblem() == nil)
    }
}
