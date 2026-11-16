import SwiftUI

@Observable @MainActor
final class BlockedPeopleModel {
    enum State: Equatable { case loading, loaded, failed(String) }

    private(set) var state: State = .loading
    private(set) var people: [BlockedPerson] = []
    private(set) var unblocking: Set<UUID> = []
    var actionError: String?

    private let moderation: any ModerationService
    private let social: any SocialService

    init(moderation: any ModerationService, social: any SocialService) {
        self.moderation = moderation
        self.social = social
    }

    func load() async {
        do throws(ModerationServiceError) {
            people = try await moderation.blockedPeople()
            state = .loaded
        } catch {
            if people.isEmpty { state = .failed(error.errorDescription ?? "Couldn't load.") }
        }
    }

    func unblock(_ person: BlockedPerson) async {
        unblocking.insert(person.id)
        defer { unblocking.remove(person.id) }
        do throws(SocialServiceError) {
            try await social.unblock(userId: person.id)
            people.removeAll { $0.id == person.id }
        } catch {
            actionError = error.errorDescription
        }
    }
}

/// Settings > Blocked people: everyone you blocked, with Unblock (guideline 1.2).
struct BlockedPeopleView: View {
    @State private var model: BlockedPeopleModel

    init(model: BlockedPeopleModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Group {
            switch model.state {
            case .loading:
                ProgressView().tint(.foamMuted).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ErrorBanner(message: message) { Task { await model.load() } }
                    .padding(Spacing.screen)
                    .frame(maxHeight: .infinity, alignment: .top)
            case .loaded where model.people.isEmpty:
                EmptyState(
                    systemImage: "hand.raised",
                    title: "Nobody blocked",
                    message: "Block someone from the ⋯ menu on their profile. They can't find or follow you, and you don't see their splits or plans, in crews too."
                )
            case .loaded:
                List {
                    Section {
                        ForEach(model.people) { person in
                            row(person)
                        }
                    } footer: {
                        Text("Blocked people can't find or follow you. In a crew you share, they show as \"Blocked player\" and you don't see their splits, plans or duels. They aren't told.")
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .screenBackground()
        .navigationTitle("Blocked people")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .alert("That didn't work", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
        .animation(Motion.standard, value: model.people)
    }

    private func row(_ person: BlockedPerson) -> some View {
        HStack(spacing: Spacing.s) {
            Avatar(name: person.displayName, color: person.avatarColor, photoPath: person.avatarPath, size: .s)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.displayName).textStyle(.headline).foregroundStyle(.foam)
                Text("@\(person.username)").textStyle(.caption).foregroundStyle(.foamMuted)
            }
            Spacer()
            if model.unblocking.contains(person.id) {
                ProgressView().tint(.foamMuted)
            } else {
                Button("Unblock") { Task { await model.unblock(person) } }
                    .buttonStyle(.bordered)
                    .tint(.foam)
            }
        }
        .listRowBackground(Color.surface)
    }
}

#Preview {
    let environment = AppEnvironment.mock()
    NavigationStack {
        BlockedPeopleView(model: BlockedPeopleModel(moderation: environment.moderation, social: environment.social))
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}
