import SwiftUI

@Observable @MainActor
final class CompetitionFormModel {
    enum Mode: Equatable {
        case create(crewId: UUID)
        case edit(Competition)
    }

    enum EndPreset: String, CaseIterable, Identifiable {
        case endOfWeek, endOfMonth, custom
        var id: Self { self }

        var label: String {
            switch self {
            case .endOfWeek: "This week"
            case .endOfMonth: "This month"
            case .custom: "Custom"
            }
        }
    }

    let mode: Mode
    var title: String
    var prize: String
    var endPreset: EndPreset
    var customEnd: Date
    var startsLater: Bool
    var startDate: Date
    var topN: Int {
        didSet { minNights = min(minNights, topN) }
    }
    var minNights: Int
    var showsAdvanced = false

    private(set) var isSaving = false
    private(set) var errorMessage: String?
    private(set) var saved: Competition?

    private let service: any CompetitionService
    private let calendar: Calendar

    init(mode: Mode, service: any CompetitionService, calendar: Calendar = .current, now: Date = .now) {
        self.mode = mode
        self.service = service
        self.calendar = calendar
        switch mode {
        case .create:
            title = ""
            prize = ""
            endPreset = .endOfWeek
            customEnd = calendar.date(byAdding: .day, value: 14, to: now) ?? now
            startsLater = false
            startDate = calendar.date(byAdding: .hour, value: 1, to: now) ?? now
            topN = 5
            minNights = 3
        case .edit(let competition):
            title = competition.title
            prize = competition.prizeText
            endPreset = .custom
            customEnd = competition.endsAt
            startsLater = true
            startDate = competition.startsAt
            topN = competition.topN
            minNights = competition.minNights
            showsAdvanced = true
        }
    }

    var isEditing: Bool {
        if case .edit = mode { true } else { false }
    }

    var start: Date { startsLater ? startDate : .now }

    var end: Date {
        switch endPreset {
        case .endOfWeek: Self.endOfWeek(after: start, calendar: calendar)
        case .endOfMonth: Self.endOfMonth(after: start, calendar: calendar)
        case .custom: customEnd
        }
    }

    // MARK: Validation

    var titleStatus: FieldStatus {
        let count = Validation.trimmed(title).count
        if count > Validation.competitionTitleLength.upperBound {
            return .error("Keep it to \(Validation.competitionTitleLength.upperBound) characters.")
        }
        return .help("e.g. \"October Split-off\"")
    }

    var prizeStatus: FieldStatus {
        let count = Validation.trimmed(prize).count
        if count > Validation.prizeLength.upperBound {
            return .error("Keep it to \(Validation.prizeLength.upperBound) characters.")
        }
        return .help("\(count)/\(Validation.prizeLength.upperBound). Keep it friendly, e.g. \"Loser picks the next bar\".")
    }

    var dateProblem: String? {
        if startsLater, startDate <= .now { return "The start has to be in the future." }
        if end <= start { return "The end has to come after the start." }
        return nil
    }

    var canSave: Bool {
        Validation.isValidCompetitionTitle(title) && Validation.isValidPrize(prize) && dateProblem == nil
            && Validation.topNRange.contains(topN) && (1...topN).contains(minNights) && !isSaving
    }

    // MARK: Saving

    func save() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            switch mode {
            case .create(let crewId):
                saved = try await service.create(NewCompetition(
                    groupId: crewId,
                    title: Validation.trimmed(title),
                    prizeText: Validation.trimmed(prize),
                    startsAt: startsLater ? startDate : nil,
                    endsAt: end,
                    topN: topN,
                    minNights: minNights
                ))
            case .edit(let competition):
                saved = try await service.update(id: competition.id, CompetitionUpdate(
                    title: Validation.trimmed(title),
                    prizeText: Validation.trimmed(prize),
                    startsAt: startDate,
                    endsAt: end,
                    topN: topN,
                    minNights: minNights
                ))
            }
        } catch {
            errorMessage = error.errorDescription
        }
    }

    // MARK: Presets

    /// The coming Sunday at 23:59 (today, if it's Sunday and not yet 23:59).
    static func endOfWeek(after date: Date, calendar: Calendar) -> Date {
        var components = DateComponents()
        components.weekday = 1
        components.hour = 23
        components.minute = 59
        return calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime) ?? date.addingTimeInterval(7 * 86_400)
    }

    /// The last day of the month at 23:59; next month's if that's already passed.
    static func endOfMonth(after date: Date, calendar: Calendar) -> Date {
        guard let monthStart = calendar.dateInterval(of: .month, for: date)?.start,
              let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart),
              let lastDay = calendar.date(byAdding: .day, value: -1, to: nextMonth),
              let end = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: lastDay)
        else { return date.addingTimeInterval(30 * 86_400) }
        if end > date { return end }
        return endOfMonth(after: nextMonth, calendar: calendar)
    }
}

/// Create or edit a competition: title, prize, when it ends, and the advanced rules.
struct CompetitionFormSheet: View {
    @State var model: CompetitionFormModel
    let onSaved: (Competition) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    FormField("Title", status: model.titleStatus) {
                        TextField("October Split-off", text: $model.title)
                            .textInputAutocapitalization(.words)
                    }
                    FormField("Prize", status: model.prizeStatus) {
                        TextField("Loser buys the first round", text: $model.prize, axis: .vertical)
                            .lineLimit(1...3)
                            .padding(.vertical, Spacing.s)
                    }

                    endSection

                    advancedSection

                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.showsAdvanced)
                .animation(Motion.respecting(reduceMotion, Motion.quick), value: model.endPreset)
                .animation(Motion.respecting(reduceMotion, Motion.quick), value: model.startsLater)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(model.isEditing ? "Save changes" : "Start competition", isLoading: model.isSaving) {
                    Task { await model.save() }
                }
                .disabled(!model.canSave)
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
                .background(Color.stout)
            }
            .screenBackground()
            .navigationTitle(model.isEditing ? "Edit competition" : "New competition")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationBackground(Color.stout)
        .sensoryFeedback(Haptics.success, trigger: model.saved) { _, saved in saved != nil }
        // Save errors play their haptic from the ErrorBanner; the inline date problem has no banner.
        .sensoryFeedback(Haptics.error, trigger: model.dateProblem) { _, problem in problem != nil }
        .onChange(of: model.saved) { _, saved in
            if let saved { onSaved(saved) }
        }
    }

    private var endSection: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Ends")
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .textCase(.uppercase)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.xs) { presetChips }
                VStack(alignment: .leading, spacing: Spacing.xs) { presetChips }
            }
            if model.endPreset == .custom {
                DatePicker("End", selection: $model.customEnd, in: model.start..., displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .tint(.foam)
            }
            Group {
                if let problem = model.dateProblem {
                    Label(problem, systemImage: "exclamationmark.circle.fill").foregroundStyle(.ruby)
                } else {
                    Text("Ends \(model.end.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))")
                        .foregroundStyle(.foamMuted)
                }
            }
            .textStyle(.callout)
            .contentTransition(reduceMotion ? .opacity : .numericText())
        }
    }

    private var presetChips: some View {
        ForEach(CompetitionFormModel.EndPreset.allCases) { preset in
            Chip(preset.label, isSelected: model.endPreset == preset) {
                model.endPreset = preset
            }
        }
    }

    private var advancedSection: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: Spacing.s) {
            Button {
                model.showsAdvanced.toggle()
            } label: {
                HStack {
                    Text("Advanced")
                        .textStyle(.headline)
                    Spacer()
                    // Under Reduce Motion the chevron swaps instead of turning.
                    Image(systemName: reduceMotion && model.showsAdvanced ? "chevron.up" : "chevron.down")
                        .rotationEffect(.degrees(model.showsAdvanced && !reduceMotion ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.foam)
                .frame(minHeight: Spacing.minTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(model.showsAdvanced ? "Shown" : "Hidden")

            if model.showsAdvanced {
                Card {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Toggle("Start later", isOn: $model.startsLater)
                                .textStyle(.headline)
                                .foregroundStyle(.foam)
                                .tint(.moss)
                                .disabled(model.isEditing)
                            if model.startsLater {
                                DatePicker("Start", selection: $model.startDate, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                                    .labelsHidden()
                                    .tint(.foam)
                            }
                            explanation(model.startsLater
                                ? "Until it starts, you can still edit it."
                                : "Starts now. Only scans from now on count.")
                        }

                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Stepper(value: $model.topN, in: Validation.topNRange) {
                                ruleLabel("Best nights that count", value: model.topN)
                            }
                            explanation("Everyone's score is the average of their best \(model.topN) nights.")
                        }

                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Stepper(value: $model.minNights, in: 1...model.topN) {
                                ruleLabel("Nights to qualify", value: model.minNights)
                            }
                            explanation("With fewer nights you're shown below everyone who qualified.")
                        }
                    }
                }
                .transition(Motion.transition(reduceMotion, .opacity.combined(with: .move(edge: .top))))
            }
        }
    }

    /// Title and value side by side; at accessibility sizes the value goes under the title to leave room for the Stepper.
    private func ruleLabel(_ title: String, value: Int) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout())
        return layout {
            Text(title)
                .textStyle(.headline)
                .foregroundStyle(.foam)
            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
            Text("\(value)")
                .textStyle(.scoreSmall)
                .foregroundStyle(.foam)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(value)))
        }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .textStyle(.callout)
            .foregroundStyle(.foamMuted)
    }
}

#Preview("New") {
    Color.stout
        .sheet(isPresented: .constant(true)) {
            CompetitionFormSheet(model: CompetitionFormModel(mode: .create(crewId: Crew.sample.id), service: MockCompetitionService(current: nil))) { _ in }
        }
        .preferredColorScheme(.dark)
}
