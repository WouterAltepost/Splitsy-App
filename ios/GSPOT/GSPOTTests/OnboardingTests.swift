import Foundation
import Testing
@testable import GSPOT

@MainActor
struct ValidationTests {
    @Test(arguments: ["abc", "wouter", "split_master_2026", "a_b", "12345678901234567890"])
    func validUsernames(_ name: String) {
        #expect(Validation.usernameProblem(name) == nil)
    }

    @Test func invalidUsernames() {
        #expect(Validation.usernameProblem("ab") == .tooShort)
        #expect(Validation.usernameProblem("123456789012345678901") == .tooLong)
        #expect(Validation.usernameProblem("wou ter") == .invalidCharacters)
        #expect(Validation.usernameProblem("wouter!") == .invalidCharacters)
        #expect(Validation.usernameProblem("Wouter") == .invalidCharacters)
        #expect(Validation.usernameProblem("wöuter") == .invalidCharacters)
    }

    @Test func usernameIsLowercasedAndTrimmed() {
        #expect(Validation.normalizedUsername("  Wouter_A ") == "wouter_a")
    }

    @Test func emails() {
        #expect(Validation.isValidEmail("wouter@example.com"))
        #expect(Validation.isValidEmail("a.b+tag@sub.example.nl"))
        #expect(!Validation.isValidEmail("wouter"))
        #expect(!Validation.isValidEmail("wouter@"))
        #expect(!Validation.isValidEmail("wouter@example"))
        #expect(!Validation.isValidEmail("wou ter@example.com"))
        #expect(Validation.normalizedEmail("  Wouter@Example.COM ") == "wouter@example.com")
    }

    @Test func displayNames() {
        #expect(Validation.isValidDisplayName("W"))
        #expect(Validation.isValidDisplayName(" Wouter "))
        #expect(!Validation.isValidDisplayName("   "))
        #expect(!Validation.isValidDisplayName(String(repeating: "a", count: 41)))
    }

    @Test func adultFromTheEighteenthBirthday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Amsterdam"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 22, hour: 9)))
        let birthday = try #require(calendar.date(from: DateComponents(year: 2008, month: 10, day: 22)))
        let dayAfter = try #require(calendar.date(from: DateComponents(year: 2008, month: 10, day: 23)))
        let leapling = try #require(calendar.date(from: DateComponents(year: 2008, month: 2, day: 29)))

        #expect(Validation.isAdult(birthDate: birthday, now: now, calendar: calendar))
        #expect(!Validation.isAdult(birthDate: dayAfter, now: now, calendar: calendar))
        #expect(Validation.isAdult(birthDate: leapling, now: now, calendar: calendar))
        #expect(!Validation.isAdult(birthDate: now, now: now, calendar: calendar))
    }

    @Test func inviteCodes() {
        #expect(Validation.normalizedInviteCode("xk7p2q") == "XK7P2Q")
        #expect(Validation.normalizedInviteCode(" XK7 P2Q ") == "XK7P2Q")
        #expect(Validation.normalizedInviteCode("XK7P2") == nil)
        #expect(Validation.normalizedInviteCode("XK7P2QQ") == nil)
        // 0, O, 1, I and L are left out of the alphabet.
        #expect(Validation.normalizedInviteCode("XK0P2Q") == nil)
        #expect(Validation.normalizedInviteCode("XKIP2Q") == nil)
        #expect(Validation.normalizedInviteCode("XKLP2Q") == nil)
    }
}

@MainActor
struct DeepLinkTests {
    @Test(arguments: ["splitsy://join/XK7P2Q", "splitsy://join/xk7p2q", "SPLITSY://join/XK7P2Q", "splitsy://JOIN/XK7P2Q/", "gspot://join/XK7P2Q"])
    func joinLinks(_ string: String) throws {
        let url = try #require(URL(string: string))
        #expect(DeepLink(url: url) == .join(code: "XK7P2Q"))
    }

    @Test(arguments: ["splitsy://join/", "splitsy://join/BAD0", "splitsy://other/XK7P2Q", "other://join/XK7P2Q", "https://example.com/join/XK7P2Q", "gspot://join/XK7P2Q/extra"])
    func rejectedLinks(_ string: String) throws {
        let url = try #require(URL(string: string))
        #expect(DeepLink(url: url) == nil)
    }
}

@MainActor
struct ProfileModelTests {
    @Test func avatarColorsAreDatabaseHex() {
        for color in AvatarColor.allCases {
            #expect(color.rawValue.wholeMatch(of: /#[0-9A-F]{6}/) != nil)
        }
        #expect(AvatarColor.clay.rawValue == "#B5654A")
    }

    @Test func profileDecodesSnakeCase() throws {
        let json = """
        {"id":"6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E01","username":"wouter","display_name":"Wouter",
         "avatar_color":"#5F8A8B","age_confirmed_at":"2026-10-22T10:00:00Z","created_at":"2026-10-22T10:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let profile = try decoder.decode(Profile.self, from: Data(json.utf8))
        #expect(profile.displayName == "Wouter")
        #expect(profile.avatarColor == .teal)
    }

    @Test func newProfileEncodesOnlyInsertableColumns() throws {
        let payload = NewProfile(id: UUID(), username: "wouter", displayName: "Wouter", avatarColor: .gold, ageConfirmedAt: .now)
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
        #expect(Set(object.keys) == ["id", "username", "display_name", "avatar_color", "age_confirmed_at"])
        #expect(object["avatar_color"] as? String == "#C9A24B")
    }

    @Test func usernameCheckReportsTakenAndAvailable() async throws {
        let model = ProfileSetupModel(userId: UUID(), ageConfirmedAt: .now, profiles: MockProfileService(latency: .zero), photos: MockPhotoService())
        model.updateUsername("Wouter")
        #expect(model.username == "wouter")
        #expect(model.usernameState == .checking)
        try await waitUntil { model.usernameState != .checking }
        #expect(model.usernameState == .taken)

        model.updateUsername("wouter_new")
        try await waitUntil { model.usernameState != .checking }
        #expect(model.usernameState == .available)

        model.updateUsername("wo")
        #expect(model.usernameState == .tooShort)
    }

    @Test func savingCreatesProfileWithAgeTimestamp() async throws {
        let confirmed = Date(timeIntervalSince1970: 1_800_000_000)
        let profiles = MockProfileService(latency: .zero)
        let model = ProfileSetupModel(
            userId: Profile.sample.id, ageConfirmedAt: confirmed, profiles: profiles, photos: MockPhotoService(), avatarColor: .rose
        )
        model.updateUsername("new_user")
        model.displayName = "  New User "
        try await waitUntil { model.usernameState == .available }
        // A new profile needs a photo or the default before Continue.
        #expect(!model.canSave)
        model.useInitials()
        #expect(model.canSave)

        let profile = try #require(await model.save())
        #expect(profile.displayName == "New User")
        #expect(profile.ageConfirmedAt == confirmed)
        #expect(profile.avatarColor == .rose)
    }
}

@MainActor
struct CodeEntryTests {
    @Test func keepsDigitsOnlyAndVerifiesAtSix() async throws {
        let model = CodeEntryModel(email: "a@b.co", auth: MockAuthService(latency: .zero))
        model.updateCode("12a 3")
        #expect(model.code == "123")
        model.updateCode("1234567890")
        try await waitUntil { !model.isVerifying && model.code.count == 6 }
        #expect(model.errorMessage == nil)
    }

    @Test func wrongCodeShowsErrorAndClears() async throws {
        let model = CodeEntryModel(email: "a@b.co", auth: MockAuthService(latency: .zero))
        model.updateCode("000000")
        try await waitUntil { model.failureCount == 1 }
        #expect(model.code.isEmpty)
        #expect(model.errorMessage == AuthServiceError.wrongOrExpiredCode.errorDescription)
    }

    @Test func resendWaitsThirtySeconds() async {
        let start = Date.now
        let model = CodeEntryModel(email: "a@b.co", auth: MockAuthService(latency: .zero), now: start)
        await model.resend(now: start.addingTimeInterval(10))
        #expect(!model.didResend)
        await model.resend(now: start.addingTimeInterval(31))
        #expect(model.didResend)
    }
}

@MainActor
struct SessionModelTests {
    @Test func signedOutUserGoesToOnboarding() async throws {
        let session = SessionModel(auth: MockAuthService(), profiles: MockProfileService(latency: .zero), store: .ephemeral())
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitUntil { session.phase != .launching }
        #expect(session.phase == .signedOut)
    }

    @Test func signedInWithoutProfileNeedsSetup() async throws {
        let auth = MockAuthService(session: AuthSession(userId: UUID(), email: "a@b.co"))
        let session = SessionModel(auth: auth, profiles: MockProfileService(latency: .zero), store: .ephemeral())
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitUntil { session.phase != .launching }
        guard case .needsProfile = session.phase else {
            Issue.record("Expected needsProfile, got \(session.phase)")
            return
        }
    }

    @Test func returningUserLandsInAppAndSignOutReturnsToOnboarding() async throws {
        let auth = MockAuthService(session: AuthSession(userId: Profile.sample.id, email: "a@b.co"), latency: .zero)
        let store = LocalStore.ephemeral()
        let session = SessionModel(auth: auth, profiles: MockProfileService(profiles: [.sample], latency: .zero), store: store)
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitUntil { session.phase == .ready(.sample) }
        #expect(store.cachedProfile == .sample)

        await session.signOut()
        try await waitUntil { session.phase == .signedOut }
        #expect(store.cachedProfile == nil)
    }

    @Test func cachedProfileSkipsTheLaunchWait() async throws {
        let store = LocalStore.ephemeral()
        store.cachedProfile = .sample
        let auth = MockAuthService(session: AuthSession(userId: Profile.sample.id, email: nil))
        let profiles = MockProfileService(profiles: [.sample], latency: .seconds(5), failure: .network)
        let session = SessionModel(auth: auth, profiles: profiles, store: store)
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitUntil { session.phase != .launching }
        #expect(session.phase == .ready(.sample))
    }

    @Test func profileCreationRunsSetupStepsThenApp() async throws {
        let auth = MockAuthService(session: AuthSession(userId: Profile.sample.id, email: nil))
        let session = SessionModel(auth: auth, profiles: MockProfileService(latency: .zero), store: .ephemeral())
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitUntil { session.phase != .launching }

        session.profileCreated(.sample)
        #expect(session.phase == .settingUp(.sample))
        session.finishSetup()
        #expect(session.phase == .ready(.sample))
    }

    @Test func inviteLinkBeforeSignInIsKept() throws {
        let store = LocalStore.ephemeral()
        let session = SessionModel(auth: MockAuthService(), profiles: MockProfileService(), store: store)
        session.open(try #require(URL(string: "splitsy://join/xk7p2q")))
        #expect(session.pendingInviteCode == "XK7P2Q")
        #expect(store.pendingInviteCode == "XK7P2Q")
        #expect(!session.isInviteSheetPresented)
    }
}

/// Polls until `condition` holds, failing after `timeout`.
@MainActor
func waitUntil(timeout: Duration = .seconds(2), _ condition: () -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !condition() {
        guard clock.now < deadline else {
            Issue.record("Timed out waiting for condition")
            return
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}
