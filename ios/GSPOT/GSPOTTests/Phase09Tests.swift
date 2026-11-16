import Foundation
import Testing
@testable import GSPOT

/// Phase 09 (App Store launch): terms, blocks in crews, reports, the scan cap and Sign in with Apple.
@MainActor
struct Phase09Tests {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    @Test func profilesFromBeforePhase09NeedTheTerms() throws {
        let base = ##""id":"6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E01","username":"sam","display_name":"Sam","avatar_color":"#B5654A","age_confirmed_at":"2026-11-01T10:00:00Z","created_at":"2026-11-01T10:00:00Z""##
        let old = try decoder().decode(Profile.self, from: Data("{\(base)}".utf8))
        #expect(old.needsTerms)
        #expect(!old.isAdmin)
        #expect(old.bannedAt == nil)
        let accepted = try decoder().decode(Profile.self, from: Data("{\(base),\"terms_version\":1,\"is_admin\":true}".utf8))
        #expect(!accepted.needsTerms)
        #expect(accepted.isAdmin)
    }

    @Test func blockedCrewMatesShowWithoutNameOrPhoto() {
        var crew = Crew.sample
        let blocked = crew.members[1].userId
        crew.members[1] = CrewMember(
            userId: blocked, role: crew.members[1].role, joinedAt: crew.members[1].joinedAt,
            profile: { var p = crew.members[1].profile; p.avatarPath = "x/y.jpg"; return p }()
        )
        let shown = LiveGroupService.hidingBlocked([crew], blocked: [blocked])[0]
        let member = try? #require(shown.members.first { $0.userId == blocked })
        #expect(member?.profile.displayName == "Blocked player")
        #expect(member?.profile.avatarPath == nil)
        #expect(shown.members.count == crew.members.count, "They stay in the crew")
        #expect(shown.members[0].profile.displayName == crew.members[0].profile.displayName)
    }

    @Test func blockedStandingsCantBeOpened() throws {
        let row = ##"{"user_id":"6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E01","username":"","display_name":"Blocked player","avatar_color":"#8C7B6B","nights_counted":1,"points":88,"qualified":true,"perfect_count":0,"best_score":88,"rank":1,"split_count":1,"is_blocked":true}"##
        #expect(try decoder().decode(Standing.self, from: Data(row.utf8)).isBlockedPlayer)
        let old = row.replacingOccurrences(of: #","is_blocked":true"#, with: "")
        #expect(try !decoder().decode(Standing.self, from: Data(old.utf8)).isBlockedPlayer)
    }

    @Test func aReportHidesItForTheReporter() async {
        let filter = ContentFilter()
        let model = ReportModel(
            kind: .avatar, targetId: UUID(), photoPath: "a/b.jpg",
            moderation: MockModerationService(latency: .zero), filter: filter
        )
        #expect(model.reasons.contains(.impersonation))
        model.reason = .offensive
        await model.send()
        #expect(model.isSent)
        #expect(filter.hidesPhoto("a/b.jpg"))
        #expect(!filter.hidesPhoto("a/other.jpg"), "A new photo shows again")
    }

    @Test func splitsCantBeReportedAsImpersonation() {
        let model = ReportModel(kind: .scan, targetId: UUID(), moderation: MockModerationService(), filter: ContentFilter())
        #expect(!model.reasons.contains(.impersonation))
    }

    @Test func thePausedPreflightDecodes() throws {
        let json = #"{"cooldown_until":null,"attempts_left":30,"scoring_paused_until":"2026-12-01T00:00:00Z"}"#
        let allowance = try decoder().decode(ScanAllowance.self, from: Data(json.utf8))
        #expect(allowance.scoringPausedUntil != nil)
        let old = try decoder().decode(ScanAllowance.self, from: Data(#"{"cooldown_until":null,"attempts_left":30}"#.utf8))
        #expect(old.scoringPausedUntil == nil)
    }

    @Test func appleGetsTheHashedNonce() {
        let raw = AppleNonce.random()
        #expect(raw.count == 32)
        #expect(AppleNonce.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func acceptingTheTermsKeepsTheFreshProfile() async {
        // The terms screen can open on a cached profile from an older build (no founder flag) and get the
        // fresh one later; accepting must not put the stale copy back.
        var fresh = Profile.sample
        fresh.termsVersion = nil
        fresh.isAdmin = true
        let profiles = MockProfileService(profiles: [fresh], latency: .zero)
        var stale = Profile.sample
        stale.termsVersion = nil
        let accepted = await TermsGateModel(profiles: profiles).accept(current: stale)
        #expect(accepted?.isAdmin == true)
        #expect(accepted?.needsTerms == false)
    }

    @Test func serverMessagesBecomeFriendly() {
        #expect(ModerationCopy.message(for: "inappropriate_text") == ModerationCopy.inappropriateText)
        #expect(ModerationCopy.message(for: "group_full") == nil)
    }
}
