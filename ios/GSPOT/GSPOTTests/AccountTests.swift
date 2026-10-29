import Foundation
import Testing
@testable import GSPOT

@MainActor
struct EditProfileTests {
    private func model() -> ProfileSetupModel {
        ProfileSetupModel(editing: .sample, profiles: MockProfileService(profiles: [.sample], latency: .zero))
    }

    @Test func startsFromTheCurrentProfileWithNothingToSave() {
        let model = model()
        #expect(model.isEditing)
        #expect(model.username == Profile.sample.username)
        #expect(model.usernameState == .available)
        #expect(!model.canSave)
    }

    @Test func ownUsernameNeedsNoCheck() {
        let model = model()
        model.updateUsername("someone")
        model.updateUsername(Profile.sample.username)
        #expect(model.usernameState == .available)
    }

    @Test func savesOnlyWhatChanged() async throws {
        let profiles = MockProfileService(profiles: [.sample], latency: .zero)
        let model = ProfileSetupModel(editing: .sample, profiles: profiles)
        model.avatarColor = .teal
        #expect(model.canSave)
        let saved = try #require(await model.save())
        #expect(saved.avatarColor == .teal)
        #expect(saved.username == Profile.sample.username)
        #expect(saved.displayName == Profile.sample.displayName)
    }
}

@MainActor
struct DeleteAccountTests {
    @Test func needsTheExactWord() {
        let model = DeleteAccountModel(auth: MockAuthService(latency: .zero))
        model.confirmation = "delete"
        #expect(!model.canDelete)
        model.confirmation = "DELET"
        #expect(!model.canDelete)
        model.confirmation = "DELETE "
        #expect(model.canDelete)
    }

    @Test func deletingSignsOut() async {
        let auth = MockAuthService(session: AuthSession(userId: Profile.sample.id, email: "a@b.c"), latency: .zero)
        let model = DeleteAccountModel(auth: auth)
        model.confirmation = "DELETE"
        await model.delete()
        #expect(auth.currentSession() == nil)
        #expect(model.errorMessage == nil)
    }
}
