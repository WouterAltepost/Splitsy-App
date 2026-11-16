import SwiftUI

/// The prize and how the crew plays, for the owner: repeating rounds, custom dates or an ongoing leaderboard.
@Observable @MainActor
final class CrewSettingsModel {
    var prize: String
    var round: RoundChoice
    private(set) var isSaving = false
    private(set) var errorMessage: String?
    private(set) var didSave = false

    let crew: Crew
    /// The round running now (or the next one), as the crew page last loaded it.
    let current: Competition?
    private let groups: any GroupService

    init(crew: Crew, current: Competition? = nil, groups: any GroupService) {
        self.crew = crew
        self.current = current ?? crew.currentCompetition()
        self.groups = groups
        prize = crew.prizeText ?? ""
        round = RoundChoice(length: crew.roundLength, current: self.current)
    }

    /// The running custom round keeps its start; only its end moves.
    var isStartLocked: Bool {
        guard let current, current.roundKind == .custom else { return false }
        return current.status() == .active && round.length == .custom
    }

    var canSave: Bool { RoundSettingsFields.isValidPrize(prize) && round.isValid && hasChanges && !isSaving }

    private var hasChanges: Bool {
        if Validation.trimmed(prize) != (crew.prizeText ?? "") || round.length != crew.roundLength { return true }
        guard round.length == .custom, let current, current.roundKind == .custom else { return round.length == .custom }
        return round.dates != RoundChoice(length: .custom, current: current).dates
    }

    /// What happens to the running round, said before saving.
    var changeNote: String? {
        let wasOngoing = current?.isOngoing == true
        switch round.length {
        case .week, .twoWeeks, .month:
            guard round.length != crew.roundLength else { return nil }
            if wasOngoing { return "The ongoing leaderboard ends now and its leader is crowned. Rounds of \(round.length.label) start straight away." }
            return "The running round keeps its end date. Rounds of \(round.length.label) start with the next one."
        case .ongoing:
            guard round.length != crew.roundLength else { return nil }
            return "The running round keeps its end date. After that, the leaderboard runs without an end."
        case .custom:
            if let current, current.roundKind == .custom, current.status() == .active { return nil }
            guard let current, current.status() == .active else { return nil }
            return "The running \(current.isOngoing ? "leaderboard" : "round") ends when your custom round starts, and its leader is crowned."
        }
    }

    func save() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let trimmed = Validation.trimmed(prize)
            try await groups.updateSettings(
                crewId: crew.id, prizeText: trimmed.isEmpty ? nil : trimmed,
                roundLength: round.length, customDates: round.length == .custom ? round.dates : nil
            )
            didSave = true
        } catch {
            errorMessage = error.errorDescription
        }
    }
}

/// How a crew plays, as the create and settings sheets edit it. Custom dates are whole days.
struct RoundChoice: Equatable {
    var length: RoundLength
    /// The first day of a custom round.
    var firstDay: Date
    /// The last day of a custom round (inclusive).
    var lastDay: Date

    static let maxDays = 366

    init(length: RoundLength = .month, current: Competition? = nil, now: Date = .now, calendar: Calendar = .current) {
        self.length = length
        if let current, current.roundKind == .custom {
            firstDay = calendar.startOfDay(for: current.startsAt)
            lastDay = calendar.startOfDay(for: current.endsAt.addingTimeInterval(-1))
        } else {
            firstDay = calendar.startOfDay(for: now)
            lastDay = calendar.date(byAdding: .day, value: 6, to: firstDay) ?? firstDay
        }
    }

    var dates: CustomRoundDates { CustomRoundDates.days(from: firstDay, to: lastDay) }

    /// Days in the custom round, both ends included.
    var dayCount: Int {
        (Calendar.current.dateComponents([.day], from: firstDay, to: lastDay).day ?? 0) + 1
    }

    var isValid: Bool {
        guard length == .custom else { return true }
        return dates.end > .now.addingTimeInterval(3_600) && dayCount >= 1 && dayCount <= Self.maxDays
    }
}

struct CrewSettingsSheet: View {
    @State var model: CrewSettingsModel
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    RoundSettingsFields(prize: $model.prize, round: $model.round, isStartLocked: model.isStartLocked)

                    if let note = model.changeNote {
                        Label(note, systemImage: "info.circle")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .symbolRenderingMode(.hierarchical)
                            .transition(.opacity)
                    }

                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .animation(Motion.quick, value: model.round)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton("Save", isLoading: model.isSaving) {
                    Task { await model.save() }
                }
                .disabled(!model.canSave)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.s)
                .background(Color.stout)
            }
            .screenBackground()
            .navigationTitle("Prize and rounds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationBackground(Color.stout)
        .sensoryFeedback(Haptics.success, trigger: model.didSave) { _, saved in saved }
        .onChange(of: model.didSave) { _, saved in
            if saved { onSaved() }
        }
    }
}

/// The prize (optional) and how the crew plays, shared by the create and settings sheets.
struct RoundSettingsFields: View {
    @Binding var prize: String
    @Binding var round: RoundChoice
    var isStartLocked = false

    static let prizeLimit = 140

    static func isValidPrize(_ prize: String) -> Bool {
        Validation.trimmed(prize).count <= prizeLimit
    }

    private var prizeStatus: FieldStatus {
        let count = Validation.trimmed(prize).count
        if count > Self.prizeLimit { return .error("Keep it to \(Self.prizeLimit) characters.") }
        return .help(count == 0 ? "Optional. Without one, it's for bragging rights." : "\(count)/\(Self.prizeLimit)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            FormField("Prize", status: prizeStatus) {
                TextField("Winner picks the next bar", text: $prize, axis: .vertical)
                    .lineLimit(1...3)
                    .textInputAutocapitalization(.sentences)
            }

            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Round length")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .textCase(.uppercase)

                VStack(spacing: Spacing.xs) {
                    HStack(spacing: Spacing.xs) {
                        option(.week)
                        option(.twoWeeks)
                        option(.month)
                    }
                    HStack(spacing: Spacing.xs) {
                        option(.custom, systemImage: "calendar")
                        option(.ongoing, systemImage: "infinity")
                    }
                }
                .sensoryFeedback(Haptics.selection, trigger: round.length)

                if round.length == .custom {
                    customDates
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Text(explanation)
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(CompetitionCopy.pointsRule)
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
            }
            .animation(Motion.quick, value: round.length)
        }
    }

    private func option(_ length: RoundLength, systemImage: String? = nil) -> some View {
        let isSelected = round.length == length
        let shape = RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
        return Button {
            round.length = length
        } label: {
            HStack(spacing: Spacing.xxs) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.footnote.weight(.semibold))
                }
                Text(length.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .textStyle(.headline)
            .foregroundStyle(isSelected ? Color.stout : Color.foam)
            .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
            .background(isSelected ? Color.foam : Color.surfaceRaised, in: shape)
            .overlay { shape.strokeBorder(isSelected ? Color.clear : Color.hairline, lineWidth: 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var customDates: some View {
        let today = Calendar.current.startOfDay(for: .now)
        let latestEnd = Calendar.current.date(byAdding: .day, value: RoundChoice.maxDays - 1, to: round.firstDay) ?? round.firstDay
        return VStack(spacing: 0) {
            DatePicker(
                "Starts",
                selection: Binding(
                    get: { round.firstDay },
                    set: { newValue in
                        round.firstDay = Calendar.current.startOfDay(for: newValue)
                        if round.lastDay < round.firstDay { round.lastDay = round.firstDay }
                    }
                ),
                in: today...,
                displayedComponents: .date
            )
            .disabled(isStartLocked)
            .padding(.vertical, Spacing.xxs)
            Rectangle().fill(.hairline).frame(height: 1)
            DatePicker(
                "Ends",
                selection: Binding(
                    get: { round.lastDay },
                    set: { round.lastDay = Calendar.current.startOfDay(for: $0) }
                ),
                in: max(round.firstDay, today)...latestEnd,
                displayedComponents: .date
            )
            .padding(.vertical, Spacing.xxs)
        }
        .textStyle(.body)
        .foregroundStyle(.foam)
        .tint(.gold)
        .padding(.horizontal, Spacing.s)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).strokeBorder(.hairline, lineWidth: 1)
        }
    }

    private var explanation: String {
        switch round.length {
        case .week, .twoWeeks, .month:
            return "Back-to-back rounds. When one ends, its winner is crowned and the next starts straight away."
        case .custom:
            let days = round.dayCount == 1 ? "1 day" : "\(round.dayCount) days"
            let last = round.lastDay.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            let lock = isStartLocked ? " The round is running, so only the end can move." : ""
            return "\(days), ending after \(last). Then the winner is crowned and the leaderboard carries on without an end until you pick new dates.\(lock)"
        case .ongoing:
            return "One leaderboard without an end date. Nobody is crowned until you switch to rounds or dates."
        }
    }
}

#Preview {
    Color.stout
        .sheet(isPresented: .constant(true)) {
            CrewSettingsSheet(model: CrewSettingsModel(crew: .sample, groups: MockGroupService())) {}
        }
        .preferredColorScheme(.dark)
}
