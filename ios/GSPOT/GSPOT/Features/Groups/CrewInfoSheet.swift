import PhotosUI
import SwiftUI
import UIKit

/// Everything about a crew that isn't the leaderboard, behind the i button: invite code, crew settings,
/// duels, members, past rounds and leaving.
struct CrewInfoSheet: View {
    let model: GroupDetailModel
    /// Closes the sheet and pushes the round's leaderboard on the crew page's stack.
    let onOpenRound: (Competition) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment
    @State private var isSettingsPresented = false
    @State private var isLeaveConfirmationPresented = false
    @State private var isNewCodeConfirmationPresented = false
    @State private var memberToRemove: CrewMember?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var didCopy = false
    @State private var isReportPresented = false

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                if let crew = model.crew {
                    VStack(alignment: .leading, spacing: Spacing.l) {
                        inviteCard(crew)
                        crewCard(crew)
                        DuelsSection(model: model)
                        members(crew)
                        pastRounds
                        VStack(spacing: Spacing.xs) {
                            DestructiveButton("Leave crew") { isLeaveConfirmationPresented = true }
                            if !model.isOwner {
                                Button("Report this crew", systemImage: "flag") { isReportPresented = true }
                                    .textStyle(.callout)
                                    .foregroundStyle(.foamMuted)
                                    .frame(minHeight: Spacing.minTouchTarget)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, Spacing.screen)
                    .padding(.vertical, Spacing.m)
                }
            }
            .screenBackground()
            .navigationTitle(model.crew?.name ?? "Crew")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationBackground(Color.stout)
        .busyOverlay(model.isWorking, label: model.workingLabel)
        .sheet(isPresented: $isSettingsPresented) {
            if let crew = model.crew {
                CrewSettingsSheet(model: CrewSettingsModel(crew: crew, current: model.competition, groups: model.groups)) {
                    isSettingsPresented = false
                    model.settingsSaved()
                    Task { await environment.reminders.refreshRoundEnds(groups: model.groups, me: model.me) }
                }
            }
        }
        .sheet(isPresented: $isReportPresented) {
            if let crew = model.crew {
                ReportSheet(model: ReportModel(
                    kind: .crew, targetId: crew.id, photoPath: crew.photoPath,
                    moderation: environment.moderation, filter: environment.contentFilter
                ))
            }
        }
        .sheet(isPresented: $model.isChallengePresented) {
            ChallengeSheet(model: ChallengeModel(crewId: model.crewId, members: model.challengeable, competitions: model.competitions)) {
                model.challengeSent()
            }
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil
            Task {
                guard let image = await PickedPhoto.image(from: item) else {
                    model.actionError = PhotoServiceError.badImage.errorDescription
                    return
                }
                await model.setPhoto(image)
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
        .confirmationDialog("Leave \(model.crew?.name ?? "this crew")?", isPresented: $isLeaveConfirmationPresented, titleVisibility: .visible) {
            Button("Leave crew", role: .destructive) { Task { await model.leave() } }
        } message: {
            Text(leaveMessage)
        }
        .confirmationDialog("Make a new invite code?", isPresented: $isNewCodeConfirmationPresented, titleVisibility: .visible) {
            Button("New code") { Task { await model.regenerateCode() } }
        } message: {
            Text("The current code and link stop working. Members stay in the crew.")
        }
        .confirmationDialog(
            "Remove \(memberToRemove?.profile.displayName ?? "member")?",
            isPresented: Binding(get: { memberToRemove != nil }, set: { if !$0 { memberToRemove = nil } }),
            titleVisibility: .visible,
            presenting: memberToRemove
        ) { member in
            Button("Remove from crew", role: .destructive) { Task { await model.remove(member) } }
        } message: { _ in
            Text("They lose access to the crew straight away. They can rejoin with the invite code.")
        }
        .sensoryFeedback(Haptics.success, trigger: didCopy) { _, copied in copied }
    }

    // MARK: Invite

    private func inviteCard(_ crew: Crew) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Invite code")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .textCase(.uppercase)
                HStack(alignment: .center, spacing: Spacing.s) {
                    Text(crew.inviteCode)
                        .font(.system(.title, design: .monospaced, weight: .semibold))
                        .tracking(4)
                        .foregroundStyle(.foam)
                        .contentTransition(reduceMotion ? .opacity : .numericText())
                        .textSelection(.enabled)
                        .accessibilityLabel("Invite code \(crew.inviteCode.map(String.init).joined(separator: " "))")
                    Spacer(minLength: 0)
                    Button {
                        UIPasteboard.general.string = crew.inviteCode
                        didCopy = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            didCopy = false
                        }
                    } label: {
                        Label(didCopy ? "Copied" : "Copy", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(minHeight: Spacing.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                ShareLink(item: crew.inviteMessage) {
                    Label("Share invite link", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FilledButtonStyle(fill: .foam, foreground: .stout))
                if model.isOwner {
                    Button("New invite code", systemImage: "arrow.triangle.2.circlepath") {
                        isNewCodeConfirmationPresented = true
                    }
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .frame(minHeight: Spacing.minTouchTarget)
                }
            }
        }
    }

    // MARK: Crew

    private func crewCard(_ crew: Crew) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                infoRow(title: "Prize", value: CompetitionCopy.prize(crew.prizeText), systemImage: "gift")
                infoRow(title: "Rounds", value: CompetitionCopy.rounds(crew.roundLength, current: model.competition), systemImage: "calendar")
                if model.isOwner {
                    Rectangle().fill(.hairline).frame(height: 1)
                    Button("Change prize and rounds", systemImage: "slider.horizontal.3") { isSettingsPresented = true }
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                        .frame(minHeight: Spacing.minTouchTarget)
                    HStack(spacing: Spacing.m) {
                        PhotosPicker(selection: $pickedPhoto, matching: .images) {
                            PickerLabel(title: crew.photoPath == nil ? "Add crew photo" : "Change crew photo", systemImage: "photo")
                        }
                        if model.isPhotoSaving {
                            ProgressView().tint(.foamMuted)
                        }
                        Spacer(minLength: 0)
                        if crew.photoPath != nil, !model.isPhotoSaving {
                            Button("Remove", role: .destructive) { Task { await model.removePhoto() } }
                                .textStyle(.callout)
                                .frame(minHeight: Spacing.minTouchTarget)
                        }
                    }
                } else {
                    Text("The owner sets the prize, the round length and the crew photo.")
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                }
            }
        }
    }

    private func infoRow(title: String, value: String, systemImage: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Image(systemName: systemImage)
                .foregroundStyle(.foamMuted)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .textCase(.uppercase)
                Text(value)
                    .textStyle(.body)
                    .foregroundStyle(.foam)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Members

    private func members(_ crew: Crew) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Members")
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                Spacer()
                Text("\(crew.members.count)/\(Crew.maxMembers)")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .monospacedDigit()
            }
            VStack(spacing: Spacing.xxs) {
                ForEach(crew.sortedMembers) { member in
                    memberRow(member)
                }
            }
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: crew.members)
        }
    }

    private func memberRow(_ member: CrewMember) -> some View {
        HStack(spacing: Spacing.s) {
            Avatar(name: member.profile.displayName, color: member.profile.avatarColor, photoPath: member.profile.avatarPath, size: .s)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.userId == model.me ? "\(member.profile.displayName) (you)" : member.profile.displayName)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                Text("@\(member.profile.username)")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            Spacer(minLength: 0)
            if member.role == .owner {
                Text("Owner")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .padding(.horizontal, Spacing.xs)
                    .padding(.vertical, 3)
                    .overlay { Capsule().strokeBorder(.foamMuted, lineWidth: 1) }
            } else if model.isOwner {
                Menu {
                    Button("Remove from crew", systemImage: "person.badge.minus", role: .destructive) {
                        memberToRemove = member
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.foamMuted)
                        .frame(width: Spacing.minTouchTarget, height: Spacing.minTouchTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Options for \(member.profile.displayName)")
            }
        }
        .padding(.vertical, Spacing.xxs)
        .accessibilityElement(children: .contain)
    }

    // MARK: Past rounds

    @ViewBuilder
    private var pastRounds: some View {
        if !model.past.isEmpty || model.pastFailed {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Past rounds")
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                if model.pastFailed {
                    ErrorBanner(message: "Couldn't load past rounds.") { await model.refresh() }
                }
                ForEach(model.past) { past in
                    Button { onOpenRound(past.competition) } label: {
                        PastCompetitionRow(past: past)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var leaveMessage: String {
        guard let crew = model.crew else { return "" }
        if crew.members.count <= 1 { return "You're the last member, so the crew and its rounds will be deleted." }
        if model.isOwner { return "Ownership passes to the member who's been here longest. You can rejoin with the invite code." }
        return "You can rejoin with the invite code."
    }
}

/// A `PhotosPicker` label: its closure isn't on the main actor, so the styled label lives in its own view.
struct PickerLabel: View {
    let title: String
    let systemImage: String
    /// For a label on a glass capsule.
    var horizontalPadding: CGFloat = 0

    var body: some View {
        Label(title, systemImage: systemImage)
            .textStyle(.headline)
            .foregroundStyle(.foam)
            .padding(.horizontal, horizontalPadding)
            .frame(minHeight: Spacing.minTouchTarget)
            .contentShape(Capsule())
    }
}
