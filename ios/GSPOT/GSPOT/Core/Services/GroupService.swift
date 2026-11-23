import Foundation
import Supabase

nonisolated enum GroupServiceError: LocalizedError, Equatable {
    case network
    case profileRequired
    /// `invalid_group_name` or `invalid_emoji`.
    case invalidCrew
    case invalidCode
    case crewFull
    case notMember
    case notOwner
    /// `invalid_prize` or `invalid_round_length`.
    case invalidSettings
    /// `invalid_round_dates`.
    case invalidDates
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .profileRequired: "Finish setting up your profile first."
        case .invalidCrew: "Pick a name of up to 30 characters and an emoji."
        case .invalidCode: "No crew has that code. Check it and try again."
        case .crewFull: "That crew is full (\(Crew.maxMembers) members)."
        case .notMember: "You're no longer in this crew."
        case .notOwner: "Only the crew's owner can do that."
        case .invalidSettings: "Keep the prize under 140 characters and pick a round length."
        case .invalidDates: "Pick an end date after the start, at most a year later, and not in the past."
        case .unknown(let message): message
        }
    }
}

/// Something changed in an open crew: refetch what's on screen.
nonisolated enum CrewLiveEvent: Equatable, Sendable {
    /// A member scanned, or a failed scan was scored on retry (any status; standings count scored splits, at a bar or not).
    case scanChanged(userId: UUID)
    /// Someone joined, left, was removed or changed role.
    case membersChanged
}

/// Crews: create, join by code, leave, members, recent splits and live updates.
protocol GroupService: AnyObject {
    /// Your crews with members and their running round, after starting any round that was due.
    /// RLS returns only your crews.
    func myCrews() async throws(GroupServiceError) -> [Crew]
    /// `nil` when you're not (or no longer) a member.
    func crew(id: UUID) async throws(GroupServiceError) -> Crew?
    /// Also starts the crew's first round. An empty prize means none. `customDates` only with `.custom`.
    func createCrew(
        name: String, emoji: String, prizeText: String?, roundLength: RoundLength, customDates: CustomRoundDates?
    ) async throws(GroupServiceError) -> Crew
    /// Owner only. The prize also changes on the running round. A repeating length applies from the next round
    /// (an ongoing leaderboard stops straight away); custom dates take over the running round from their start.
    func updateSettings(
        crewId: UUID, prizeText: String?, roundLength: RoundLength, customDates: CustomRoundDates?
    ) async throws(GroupServiceError)
    /// Owner only: "keep it ongoing" after a custom round ended.
    func dismissRoundChoice(crewId: UUID) async throws(GroupServiceError)
    /// Owner only: sets the crew photo (a key in the `crew-photos` bucket), or clears it with `nil`.
    func setPhoto(crewId: UUID, path: String?) async throws(GroupServiceError)
    /// `nil` when no crew has that code.
    func preview(code: String) async throws(GroupServiceError) -> CrewPreview?
    /// Idempotent: joining a crew you're already in just returns it.
    func join(code: String) async throws(GroupServiceError) -> Crew
    func leave(crewId: UUID) async throws(GroupServiceError)
    func removeMember(crewId: UUID, userId: UUID) async throws(GroupServiceError)
    /// Returns the new code.
    func regenerateCode(crewId: UUID) async throws(GroupServiceError) -> String
    /// The crew's splits this round (feedback round 7): scored, counting for this crew (or all crews), since `since`
    /// (the running round's start) and since each member joined. At most 30, newest first, with bar names.
    func recentSplits(crewId: UUID, members: [CrewMember], since: Date?) async throws(GroupServiceError) -> [Scan]
    /// Realtime changes for an open crew screen. Cancelling the iterating task unsubscribes.
    func liveUpdates(crewId: UUID, memberIds: [UUID]) -> AsyncStream<CrewLiveEvent>
}

final class LiveGroupService: GroupService {
    private let client: SupabaseClient

    /// Members with profiles, plus only the round that hasn't ended yet.
    private static let crewSelect = "*, group_members(user_id, role, joined_at, profiles(*)), competitions(*)"

    init(client: SupabaseClient) {
        self.client = client
    }

    func myCrews() async throws(GroupServiceError) -> [Crew] {
        do {
            // Rounds start on demand: make sure every crew in the list has its running round.
            try await client.rpc("ensure_my_rounds").execute()
            async let crews: [Crew] = client.from("groups")
                .select(Self.crewSelect)
                .gt("competitions.ends_at", value: Self.nowString())
                .order("created_at", ascending: false)
                .execute()
                .value
            async let blocked = blockedIds()
            return try await Self.hidingBlocked(crews, blocked: blocked)
        } catch {
            throw Self.map(error)
        }
    }

    func crew(id: UUID) async throws(GroupServiceError) -> Crew? {
        do {
            async let rows: [Crew] = client.from("groups")
                .select(Self.crewSelect)
                .eq("id", value: id)
                .gt("competitions.ends_at", value: Self.nowString())
                .limit(1)
                .execute()
                .value
            async let blocked = blockedIds()
            return try await Self.hidingBlocked(rows, blocked: blocked).first
        } catch {
            throw Self.map(error)
        }
    }

    /// People you blocked (phase 09). A failure shows them as they are rather than failing the crew.
    private func blockedIds() async -> Set<UUID> {
        let rows: [BlockedRow]? = try? await client.from("user_blocks").select("blocked_id").execute().value
        return Set(rows?.map(\.blockedId) ?? [])
    }

    private nonisolated struct BlockedRow: Decodable, Sendable {
        let blockedId: UUID
        enum CodingKeys: String, CodingKey { case blockedId = "blocked_id" }
    }

    /// Crew mates you blocked stay in the crew (you can leave it), shown as "Blocked player" without a photo.
    nonisolated static func hidingBlocked(_ crews: [Crew], blocked: Set<UUID>) -> [Crew] {
        guard !blocked.isEmpty else { return crews }
        return crews.map { crew in
            var crew = crew
            crew.members = crew.members.map { member in
                guard blocked.contains(member.userId) else { return member }
                return CrewMember(
                    userId: member.userId, role: member.role, joinedAt: member.joinedAt,
                    profile: member.profile.anonymisedAsBlocked()
                )
            }
            return crew
        }
    }

    func createCrew(
        name: String, emoji: String, prizeText: String?, roundLength: RoundLength, customDates: CustomRoundDates?
    ) async throws(GroupServiceError) -> Crew {
        do {
            let dates = roundLength == .custom ? customDates : nil
            let params = CreateParams(
                name: name, emoji: emoji, prizeText: prizeText, roundLength: roundLength,
                customStartsAt: dates?.start, customEndsAt: dates?.end
            )
            return try await client.rpc("create_group", params: params).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func updateSettings(
        crewId: UUID, prizeText: String?, roundLength: RoundLength, customDates: CustomRoundDates?
    ) async throws(GroupServiceError) {
        do {
            let dates = roundLength == .custom ? customDates : nil
            let params = SettingsParams(
                forGroup: crewId, prizeText: prizeText ?? "", roundLength: roundLength,
                customStartsAt: dates?.start, customEndsAt: dates?.end
            )
            try await client.rpc("update_crew_settings", params: params).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func dismissRoundChoice(crewId: UUID) async throws(GroupServiceError) {
        do {
            try await client.rpc("dismiss_round_choice", params: ForGroupParams(forGroup: crewId)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct ForGroupParams: Encodable, Sendable {
        let forGroup: UUID

        enum CodingKeys: String, CodingKey {
            case forGroup = "for_group"
        }
    }

    func setPhoto(crewId: UUID, path: String?) async throws(GroupServiceError) {
        do {
            try await client.rpc("set_crew_photo", params: PhotoParams(forGroup: crewId, photoPath: path)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    /// Always sends `photo_path`, so `nil` clears the photo.
    private nonisolated struct PhotoParams: Encodable, Sendable {
        let forGroup: UUID
        let photoPath: String?

        enum CodingKeys: String, CodingKey {
            case forGroup = "for_group"
            case photoPath = "photo_path"
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(forGroup, forKey: .forGroup)
            try container.encode(photoPath, forKey: .photoPath)
        }
    }

    func preview(code: String) async throws(GroupServiceError) -> CrewPreview? {
        do {
            let rows: [CrewPreview] = try await client.rpc("group_preview_by_code", params: CodeParams(code: code)).execute().value
            return rows.first
        } catch {
            throw Self.map(error)
        }
    }

    func join(code: String) async throws(GroupServiceError) -> Crew {
        do {
            return try await client.rpc("join_group_by_code", params: CodeParams(code: code)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func leave(crewId: UUID) async throws(GroupServiceError) {
        do {
            try await client.rpc("leave_group", params: CrewParams(groupId: crewId)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func removeMember(crewId: UUID, userId: UUID) async throws(GroupServiceError) {
        do {
            try await client.rpc("remove_member", params: MemberParams(groupId: crewId, userId: userId)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func regenerateCode(crewId: UUID) async throws(GroupServiceError) -> String {
        do {
            return try await client.rpc("regenerate_invite_code", params: CrewParams(groupId: crewId)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func recentSplits(crewId: UUID, members: [CrewMember], since: Date?) async throws(GroupServiceError) -> [Scan] {
        guard !members.isEmpty else { return [] }
        let joined = Dictionary(members.map { ($0.userId, $0.joinedAt) }, uniquingKeysWith: max)
        // Nobody's split before they joined counts, so the earliest join is a safe lower bound for the query.
        let lowerBound = max(since ?? .distantPast, joined.values.min() ?? .distantPast)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        do {
            let scans: [Scan] = try await client.from("scans")
                .select("*, bars(name)")
                .in("user_id", values: members.map { $0.userId.uuidString.lowercased() })
                .eq("status", value: ScanStatus.scored.rawValue)
                .or("counts_for_group.is.null,counts_for_group.eq.\(crewId.uuidString.lowercased())")
                .gte("created_at", value: formatter.string(from: lowerBound))
                .order("created_at", ascending: false)
                .limit(60)
                .execute()
                .value
            return Array(scans.filter { scan in
                guard let joinedAt = joined[scan.userId] else { return false }
                return scan.createdAt >= joinedAt
            }.prefix(30))
        } catch {
            throw Self.map(error)
        }
    }

    func liveUpdates(crewId: UUID, memberIds: [UUID]) -> AsyncStream<CrewLiveEvent> {
        let client = client
        let crewKey = crewId.uuidString.lowercased()
        let memberKeys = memberIds.map { $0.uuidString.lowercased() }

        return AsyncStream { continuation in
            let task = Task {
                // A fresh name per subscription, so a quick close-and-reopen never reuses a channel being torn down.
                let channel = client.channel("crew-\(crewKey)-\(UUID().uuidString.prefix(8))")
                // Inserts and updates: retrying a failed scan scores the same row in place (API.md section 5).
                let scans = channel.postgresChange(
                    AnyAction.self, table: "scans", filter: .in("user_id", values: memberKeys)
                )
                let memberChanges = channel.postgresChange(
                    AnyAction.self, table: "group_members", filter: .eq("group_id", value: crewKey)
                )
                // Deletes can't be filtered (API.md section 6); their old record still carries the primary key.
                let memberDeletes = channel.postgresChange(DeleteAction.self, table: "group_members")

                do {
                    try await channel.subscribeWithError()
                } catch {
                    continuation.finish()
                    await client.removeChannel(channel)
                    return
                }

                await withDiscardingTaskGroup { group in
                    group.addTask {
                        for await change in scans {
                            let record: [String: AnyJSON]
                            switch change {
                            case .insert(let insert): record = insert.record
                            case .update(let update): record = update.record
                            case .delete: continue
                            }
                            guard let id = record["user_id"]?.stringValue.flatMap(UUID.init(uuidString:)) else { continue }
                            continuation.yield(.scanChanged(userId: id))
                        }
                    }
                    group.addTask {
                        for await _ in memberChanges {
                            continuation.yield(.membersChanged)
                        }
                    }
                    group.addTask {
                        for await delete in memberDeletes where delete.oldRecord["group_id"]?.stringValue?.lowercased() == crewKey {
                            continuation.yield(.membersChanged)
                        }
                    }
                }
                await client.removeChannel(channel)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Parameters

    /// Custom dates are left out unless set, so the server's defaults apply.
    private nonisolated struct CreateParams: Encodable, Sendable {
        let name: String
        let emoji: String
        let prizeText: String?
        let roundLength: RoundLength
        let customStartsAt: Date?
        let customEndsAt: Date?

        enum CodingKeys: String, CodingKey {
            case name
            case emoji
            case prizeText = "prize_text"
            case roundLength = "round_length"
            case customStartsAt = "custom_starts_at"
            case customEndsAt = "custom_ends_at"
        }
    }

    private nonisolated struct SettingsParams: Encodable, Sendable {
        let forGroup: UUID
        /// Empty clears the prize.
        let prizeText: String
        let roundLength: RoundLength
        let customStartsAt: Date?
        let customEndsAt: Date?

        enum CodingKeys: String, CodingKey {
            case forGroup = "for_group"
            case prizeText = "prize_text"
            case roundLength = "round_length"
            case customStartsAt = "custom_starts_at"
            case customEndsAt = "custom_ends_at"
        }
    }

    private nonisolated struct CodeParams: Encodable, Sendable {
        let code: String

        enum CodingKeys: String, CodingKey {
            case code
        }
    }

    private nonisolated struct CrewParams: Encodable, Sendable {
        let groupId: UUID

        enum CodingKeys: String, CodingKey {
            case groupId = "group_id"
        }
    }

    private nonisolated struct MemberParams: Encodable, Sendable {
        let groupId: UUID
        let userId: UUID

        enum CodingKeys: String, CodingKey {
            case groupId = "group_id"
            case userId = "user_id"
        }
    }

    private static func nowString() -> String {
        ISO8601DateFormatter().string(from: .now)
    }

    private static func map(_ error: any Error) -> GroupServiceError {
        if error is URLError { return .network }
        if let postgrest = error as? PostgrestError {
            switch postgrest.message {
            case "profile_required": return .profileRequired
            case "invalid_group_name", "invalid_emoji": return .invalidCrew
            case "invalid_invite_code": return .invalidCode
            case "group_full": return .crewFull
            case "not_a_member": return .notMember
            case "not_group_owner", "cannot_remove_self": return .notOwner
            case "invalid_prize", "invalid_round_length": return .invalidSettings
            case "invalid_round_dates": return .invalidDates
            case "member_not_found": return .unknown("That person already left the crew.")
            default: return .unknown(ModerationCopy.message(for: postgrest.message) ?? postgrest.message)
            }
        }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests: crews live in memory, so creating, joining and leaving behave like the real thing.
final class MockGroupService: GroupService {
    var crews: [Crew]
    /// Crews that `preview`/`join` can find by code without being a member yet.
    var joinable: [Crew]
    var splits: [Scan]
    var latency: Duration
    var failure: GroupServiceError?
    let me: Profile

    init(
        crews: [Crew] = Crew.samples,
        joinable: [Crew] = [Crew(
            id: UUID(uuidString: "C0FFEE00-0000-4000-8000-000000000003")!, name: "Sunday Session", emoji: "🌙",
            inviteCode: "H8KQ3Z", createdBy: Profile.crewSamples[3].id, createdAt: .now,
            members: Crew.quietSample.members.filter { $0.userId != Profile.sample.id }
        )],
        splits: [Scan] = Scan.historySamples,
        latency: Duration = .milliseconds(400),
        failure: GroupServiceError? = nil,
        me: Profile = .sample
    ) {
        self.crews = crews
        self.joinable = joinable
        self.splits = splits
        self.latency = latency
        self.failure = failure
        self.me = me
    }

    func myCrews() async throws(GroupServiceError) -> [Crew] {
        try await simulate()
        return crews
    }

    func crew(id: UUID) async throws(GroupServiceError) -> Crew? {
        try await simulate()
        return crews.first { $0.id == id }
    }

    func createCrew(
        name: String, emoji: String, prizeText: String?, roundLength: RoundLength, customDates: CustomRoundDates?
    ) async throws(GroupServiceError) -> Crew {
        try await simulate()
        guard Validation.isValidCrewName(name), !emoji.isEmpty else { throw .invalidCrew }
        let prize = prizeText.map(Validation.trimmed).flatMap { $0.isEmpty ? nil : $0 }
        if let prize, prize.count > 140 { throw .invalidSettings }
        let id = UUID()
        let crew = Crew(
            id: id, name: Validation.trimmed(name), emoji: emoji, inviteCode: "N3WCRW", createdBy: me.id, createdAt: .now,
            prizeText: prize, roundLength: roundLength,
            members: [CrewMember(userId: me.id, role: .owner, joinedAt: .now, profile: me)],
            competitions: [Self.round(crewId: id, prize: prize, length: roundLength, dates: customDates)]
        )
        crews.insert(crew, at: 0)
        return crew
    }

    func updateSettings(
        crewId: UUID, prizeText: String?, roundLength: RoundLength, customDates: CustomRoundDates?
    ) async throws(GroupServiceError) {
        try await simulate()
        guard let index = crews.firstIndex(where: { $0.id == crewId }) else { throw .notMember }
        guard crews[index].isOwner(me.id) else { throw .notOwner }
        let prize = prizeText.map(Validation.trimmed).flatMap { $0.isEmpty ? nil : $0 }
        if let prize, prize.count > 140 { throw .invalidSettings }
        crews[index].prizeText = prize
        crews[index].roundLength = roundLength
        crews[index].roundChoicePending = false
        for round in crews[index].competitions.indices where crews[index].competitions[round].endsAt > .now {
            crews[index].competitions[round].prizeText = prize
        }
        if roundLength == .custom || crews[index].currentCompetition()?.isOngoing == true {
            crews[index].competitions = [Self.round(crewId: crewId, prize: prize, length: roundLength, dates: customDates)]
        }
    }

    func dismissRoundChoice(crewId: UUID) async throws(GroupServiceError) {
        try await simulate()
        guard let index = crews.firstIndex(where: { $0.id == crewId }) else { throw .notMember }
        crews[index].roundChoicePending = false
    }

    /// What the server starts: custom dates as picked, ongoing without an end, otherwise one round of the length.
    private static func round(crewId: UUID, prize: String?, length: RoundLength, dates: CustomRoundDates?) -> Competition {
        var round = Competition.firstRound(crewId: crewId, prizeText: prize, length: length)
        if length == .custom, let dates {
            round.startsAt = max(dates.start, .now)
            round.endsAt = dates.end
        }
        return round
    }

    func setPhoto(crewId: UUID, path: String?) async throws(GroupServiceError) {
        try await simulate()
        guard let index = crews.firstIndex(where: { $0.id == crewId }) else { throw .notMember }
        guard crews[index].isOwner(me.id) else { throw .notOwner }
        crews[index].photoPath = path
    }

    func preview(code: String) async throws(GroupServiceError) -> CrewPreview? {
        try await simulate()
        guard let crew = (crews + joinable).first(where: { $0.inviteCode == code }) else { return nil }
        return CrewPreview(
            id: crew.id, name: crew.name, emoji: crew.emoji, memberCount: crew.members.count,
            isMember: crews.contains { $0.id == crew.id }
        )
    }

    func join(code: String) async throws(GroupServiceError) -> Crew {
        try await simulate()
        if let existing = crews.first(where: { $0.inviteCode == code }) { return existing }
        guard var crew = joinable.first(where: { $0.inviteCode == code }) else { throw .invalidCode }
        guard crew.members.count < Crew.maxMembers else { throw .crewFull }
        crew.members.append(CrewMember(userId: me.id, role: .member, joinedAt: .now, profile: me))
        joinable.removeAll { $0.id == crew.id }
        crews.insert(crew, at: 0)
        return crew
    }

    func leave(crewId: UUID) async throws(GroupServiceError) {
        try await simulate()
        crews.removeAll { $0.id == crewId }
    }

    func removeMember(crewId: UUID, userId: UUID) async throws(GroupServiceError) {
        try await simulate()
        guard let index = crews.firstIndex(where: { $0.id == crewId }) else { throw .notMember }
        guard crews[index].isOwner(me.id) else { throw .notOwner }
        crews[index].members.removeAll { $0.userId == userId }
    }

    func regenerateCode(crewId: UUID) async throws(GroupServiceError) -> String {
        try await simulate()
        guard let index = crews.firstIndex(where: { $0.id == crewId }) else { throw .notMember }
        let code = String((0..<6).map { _ in Validation.inviteCodeAlphabet.randomElement()! })
        let old = crews[index]
        crews[index] = Crew(
            id: old.id, name: old.name, emoji: old.emoji, photoPath: old.photoPath, inviteCode: code, createdBy: old.createdBy,
            createdAt: old.createdAt, prizeText: old.prizeText, roundLength: old.roundLength,
            members: old.members, competitions: old.competitions
        )
        return code
    }

    func recentSplits(crewId: UUID, members: [CrewMember], since: Date?) async throws(GroupServiceError) -> [Scan] {
        try await simulate()
        let memberIds = Set(members.map(\.userId))
        return splits.filter { memberIds.contains($0.userId) }
    }

    func liveUpdates(crewId: UUID, memberIds: [UUID]) -> AsyncStream<CrewLiveEvent> {
        AsyncStream { _ in }
    }

    private func simulate() async throws(GroupServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
