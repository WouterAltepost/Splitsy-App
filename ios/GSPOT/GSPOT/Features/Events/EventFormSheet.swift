import SwiftUI

/// What the create/edit sheet opens with. Identifiable so it can drive `.sheet(item:)`.
struct EventFormRequest: Identifiable {
    let id = UUID()
    let mode: EventFormModel.Mode
}

@Observable @MainActor
final class EventFormModel {
    enum Mode: Equatable {
        /// A new plan; `bar` is prefilled from the bar sheet's "Plan here".
        case create(crewId: UUID, bar: Bar?)
        case edit(CrewEvent)
    }

    enum PlaceKind: String, CaseIterable, Identifiable {
        case knownBar, otherPlace
        var id: Self { self }

        var label: String {
            switch self {
            case .knownBar: "Known bar"
            case .otherPlace: "Other place"
            }
        }
    }

    let mode: Mode
    var title: String
    var placeKind: PlaceKind
    var bar: Bar?
    var locationText: String
    var startsAt: Date
    var note: String
    var isBarPickerPresented = false

    private(set) var isSaving = false
    private(set) var errorMessage: String?
    private(set) var saved: CrewEvent?

    private let service: any EventService
    private let originalStart: Date?

    init(mode: Mode, service: any EventService, calendar: Calendar = .current, now: Date = .now) {
        self.mode = mode
        self.service = service
        switch mode {
        case .create(_, let bar):
            title = ""
            placeKind = .knownBar
            self.bar = bar
            locationText = ""
            startsAt = Self.defaultStart(after: now, calendar: calendar)
            note = ""
            originalStart = nil
        case .edit(let event):
            title = event.title == EventCopy.defaultTitle ? "" : event.title
            placeKind = event.barId != nil || event.locationText == nil ? .knownBar : .otherPlace
            bar = event.bar
            locationText = event.locationText ?? ""
            startsAt = event.startsAt
            note = event.note ?? ""
            originalStart = event.startsAt
        }
    }

    var isEditing: Bool {
        if case .edit = mode { true } else { false }
    }

    private var crewId: UUID {
        switch mode {
        case .create(let crewId, _): crewId
        case .edit(let event): event.groupId
        }
    }

    // MARK: Validation

    var titleStatus: FieldStatus {
        if Validation.trimmed(title).count > Validation.eventTitleLength.upperBound {
            return .error("Keep it to \(Validation.eventTitleLength.upperBound) characters.")
        }
        return .help("Leave it empty for \"\(EventCopy.defaultTitle)\".")
    }

    var placeStatus: FieldStatus {
        if Validation.trimmed(locationText).count > Validation.eventPlaceMaxLength {
            return .error("Keep it to \(Validation.eventPlaceMaxLength) characters.")
        }
        return .help("Optional, e.g. \"Sam's place, then the corner pub\".")
    }

    var noteStatus: FieldStatus {
        let count = Validation.trimmed(note).count
        if count > Validation.eventNoteMaxLength {
            return .error("Keep it to \(Validation.eventNoteMaxLength) characters.")
        }
        return .help("\(count)/\(Validation.eventNoteMaxLength)")
    }

    /// Editing something else on a plan that already started is fine; moving it (or a new plan) must be ahead.
    func dateProblem(at now: Date = .now) -> String? {
        if let originalStart, startsAt == originalStart { return nil }
        return startsAt > now ? nil : "Pick a time in the future."
    }

    /// The picker's lower bound: now, or the plan's own time when editing one that already started.
    var earliestStart: Date {
        min(.now, originalStart ?? .now)
    }

    var barProblem: String? {
        placeKind == .knownBar && bar == nil ? "Pick a bar, or choose Other place." : nil
    }

    var canSave: Bool {
        Validation.trimmed(title).count <= Validation.eventTitleLength.upperBound
            && Validation.trimmed(locationText).count <= Validation.eventPlaceMaxLength
            && Validation.trimmed(note).count <= Validation.eventNoteMaxLength
            && dateProblem() == nil && barProblem == nil && !isSaving
    }

    // MARK: Saving

    func save() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        let title = Validation.nonEmpty(title) ?? EventCopy.defaultTitle
        let barId = placeKind == .knownBar ? bar?.id : nil
        let locationText = placeKind == .otherPlace ? Validation.nonEmpty(locationText) : nil
        let note = Validation.nonEmpty(note)
        do {
            switch mode {
            case .create:
                saved = try await service.create(NewEvent(
                    id: UUID(), groupId: crewId, title: title, barId: barId,
                    locationText: locationText, startsAt: startsAt, note: note
                ))
            case .edit(let event):
                saved = try await service.update(id: event.id, EventUpdate(
                    title: title, barId: barId, locationText: locationText, startsAt: startsAt, note: note
                ))
            }
        } catch {
            errorMessage = error.errorDescription
        }
    }

    // MARK: Default time

    /// The coming Friday at 20:00, or the Friday after when that's less than an hour away.
    static func defaultStart(after now: Date, calendar: Calendar) -> Date {
        var components = DateComponents()
        components.weekday = 6
        components.hour = 20
        components.minute = 0
        guard let friday = calendar.nextDate(after: now.addingTimeInterval(3600), matching: components, matchingPolicy: .nextTime) else {
            return now.addingTimeInterval(86_400)
        }
        return friday
    }
}

/// Plan a night (or edit one): title, where, when and a note.
struct EventFormSheet: View {
    @State var model: EventFormModel
    let onSaved: (CrewEvent) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    FormField("Title", status: model.titleStatus) {
                        TextField(EventCopy.defaultTitle, text: $model.title)
                            .textInputAutocapitalization(.sentences)
                    }

                    placeSection

                    whenSection

                    FormField("Note", status: model.noteStatus) {
                        TextField("Upstairs if it's busy", text: $model.note, axis: .vertical)
                            .lineLimit(1...4)
                            .padding(.vertical, Spacing.s)
                    }

                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .animation(Motion.respecting(reduceMotion, Motion.quick), value: model.placeKind)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(model.isEditing ? "Save changes" : "Plan it", isLoading: model.isSaving) {
                    Task { await model.save() }
                }
                .disabled(!model.canSave)
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
                .background(Color.stout)
            }
            .screenBackground()
            .navigationTitle(model.isEditing ? "Edit plan" : "Plan a night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
            .sheet(isPresented: $model.isBarPickerPresented) {
                EventBarPickerSheet(
                    model: EventBarPickerModel(barService: environment.bars, location: environment.location),
                    selected: model.bar
                ) { bar in
                    model.bar = bar
                    model.isBarPickerPresented = false
                }
            }
        }
        .presentationBackground(Color.stout)
        .sensoryFeedback(Haptics.success, trigger: model.saved) { _, saved in saved != nil }
        .onChange(of: model.saved) { _, saved in
            if let saved { onSaved(saved) }
        }
    }

    private var placeSection: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            sectionLabel("Where")
            let picker = Picker("Where", selection: $model.placeKind) {
                ForEach(EventFormModel.PlaceKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            // Segments truncate at accessibility sizes; a menu keeps the whole label.
            if dynamicTypeSize.isAccessibilitySize {
                picker
                    .pickerStyle(.menu)
                    .tint(.foam)
            } else {
                picker.pickerStyle(.segmented)
            }

            switch model.placeKind {
            case .knownBar:
                Button { model.isBarPickerPresented = true } label: {
                    HStack(spacing: Spacing.s) {
                        Image(systemName: model.bar == nil ? "magnifyingglass" : "mappin.circle.fill")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.foamMuted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.bar?.name ?? "Choose a bar")
                                .textStyle(.headline)
                                .foregroundStyle(.foam)
                            if let address = model.bar?.address {
                                Text(address)
                                    .textStyle(.caption)
                                    .foregroundStyle(.foamMuted)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.foamFaint)
                    }
                    .padding(.horizontal, Spacing.m)
                    .frame(minHeight: 52)
                    .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).strokeBorder(.hairline, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.bar.map { "Bar: \($0.name)" } ?? "Choose a bar")
                .accessibilityHint("Opens a list of bars, nearest first")
                if let problem = model.barProblem {
                    Text(problem).textStyle(.callout).foregroundStyle(.foamMuted)
                }
            case .otherPlace:
                FormField("Place", status: model.placeStatus) {
                    TextField("Sam's place", text: $model.locationText)
                        .textInputAutocapitalization(.words)
                }
            }
        }
    }

    private var whenSection: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            sectionLabel("When")
            Card(padding: Spacing.s) {
                DatePicker("When", selection: $model.startsAt, in: model.earliestStart..., displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(.moss)
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Group {
                    if let problem = model.dateProblem(at: context.date) {
                        Label(problem, systemImage: "exclamationmark.circle.fill").foregroundStyle(.ruby)
                    } else {
                        Text(model.startsAt.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))
                            .foregroundStyle(.foamMuted)
                    }
                }
                .textStyle(.callout)
                // Save errors play their haptic from the ErrorBanner; the inline date problem has no banner.
                .sensoryFeedback(Haptics.error, trigger: model.dateProblem(at: context.date)) { _, problem in problem != nil }
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .textStyle(.caption)
            .foregroundStyle(.foamMuted)
            .textCase(.uppercase)
    }
}

#Preview("New") {
    Color.stout
        .sheet(isPresented: .constant(true)) {
            EventFormSheet(model: EventFormModel(mode: .create(crewId: Crew.sample.id, bar: Bar.samples[0]), service: MockEventService())) { _ in }
        }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("Edit") {
    Color.stout
        .sheet(isPresented: .constant(true)) {
            EventFormSheet(model: EventFormModel(mode: .edit(.otherPlaceSample), service: MockEventService())) { _ in }
        }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
