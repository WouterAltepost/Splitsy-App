import SwiftUI

@Observable @MainActor
final class AdminReportsModel {
    enum State: Equatable { case loading, loaded, failed(String) }

    private(set) var state: State = .loading
    private(set) var reports: [ModerationReport] = []
    private(set) var working: UUID?
    var actionError: String?
    /// Asks before banning.
    var banCandidate: ModerationReport?

    private let moderation: any ModerationService

    init(moderation: any ModerationService) {
        self.moderation = moderation
    }

    func load() async {
        do throws(ModerationServiceError) {
            reports = try await moderation.queue()
            state = .loaded
        } catch {
            if reports.isEmpty { state = .failed(error.errorDescription ?? "Couldn't load the reports.") }
            else { actionError = error.errorDescription }
        }
    }

    func resolve(_ report: ModerationReport, _ decision: ModerationDecision) async {
        working = report.id
        defer { working = nil }
        do throws(ModerationServiceError) {
            try await moderation.resolve(report, decision: decision, message: nil)
        } catch .alreadyHandled {
            // Someone else got there first: just refresh.
        } catch {
            actionError = error.errorDescription
            return
        }
        // One decision can close several reports (the same split, or a ban), so reload.
        await load()
    }
}

/// Settings > Reports, for founders: every open report about people and content, with Dismiss, Remove, Warn
/// and Ban (phase 09). Apple expects action within 24 hours; each new report also emails a founder.
struct AdminReportsView: View {
    @State private var model: AdminReportsModel

    init(model: AdminReportsModel) {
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
            case .loaded where model.reports.isEmpty:
                EmptyState(systemImage: "checkmark.seal", title: "All clear", message: "No open reports. New ones also arrive by email.")
            case .loaded:
                ScrollView {
                    LazyVStack(spacing: Spacing.m) {
                        ForEach(model.reports) { report in
                            ReportCard(report: report, isWorking: model.working == report.id) { decision in
                                if decision == .ban {
                                    model.banCandidate = report
                                } else {
                                    Task { await model.resolve(report, decision) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.screen)
                    .padding(.vertical, Spacing.m)
                }
                .refreshable { await model.load() }
            }
        }
        .screenBackground()
        .navigationTitle("Reports")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .animation(Motion.standard, value: model.reports)
        .confirmationDialog(
            "Suspend \(model.banCandidate?.owner?.displayName ?? "this account")?",
            isPresented: Binding(get: { model.banCandidate != nil }, set: { if !$0 { model.banCandidate = nil } }),
            titleVisibility: .visible,
            presenting: model.banCandidate
        ) { report in
            Button("Suspend account", role: .destructive) { Task { await model.resolve(report, .ban) } }
        } message: { _ in
            Text("They're signed out, leave their crews and can't sign in again. Every open report about them is closed.")
        }
        .alert("That didn't work", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
    }
}

private struct ReportCard: View {
    let report: ModerationReport
    let isWorking: Bool
    let decide: (ModerationDecision) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    Label(kindTitle, systemImage: kindSymbol)
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    Spacer()
                    Text(report.createdAt, format: .relative(presentation: .named))
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                }

                Text("\(name(report.reporter)) reported \(name(report.owner)): \(report.reasonTitle)")
                    .textStyle(.callout)
                    .foregroundStyle(.foam)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = report.note {
                    Text("“\(note)”")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let url = report.photoURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Color.surfaceRaised.overlay { ProgressView().tint(.foamMuted) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }
                ForEach(report.reportedText, id: \.self) { line in
                    Text(line)
                        .textStyle(.callout)
                        .foregroundStyle(.foam)
                        .padding(Spacing.xs)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }
                if report.reportsAboutOwner > 1 {
                    Text("\(name(report.owner)) has been reported \(report.reportsAboutOwner) times in total.")
                        .textStyle(.caption)
                        .foregroundStyle(.gold)
                }

                if isWorking {
                    ProgressView().tint(.foamMuted).frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    HStack(spacing: Spacing.xs) {
                        decision("Dismiss", .dismiss)
                        decision(report.kind == .profile ? "Reset" : "Remove", .remove)
                        decision("Warn", .warn)
                        decision("Ban", .ban, destructive: true)
                    }
                }
            }
        }
    }

    private func decision(_ title: String, _ decision: ModerationDecision, destructive: Bool = false) -> some View {
        Button(title) { decide(decision) }
            .buttonStyle(.bordered)
            .tint(destructive ? .ruby : .foam)
            .frame(maxWidth: .infinity)
            .disabled(report.owner == nil && [.warn, .ban].contains(decision))
    }

    private func name(_ person: ModerationReport.Person?) -> String {
        person.map { "@\($0.username)" } ?? "a deleted account"
    }

    private var kindTitle: String {
        switch report.kind {
        case .profile: "Person"
        case .scan: "Split"
        case .avatar: "Profile photo"
        case .crew: "Crew"
        case .plan: "Plan"
        }
    }

    private var kindSymbol: String {
        switch report.kind {
        case .profile: "person"
        case .scan: "camera"
        case .avatar: "person.crop.circle"
        case .crew: "person.3"
        case .plan: "calendar"
        }
    }
}

#Preview {
    NavigationStack {
        AdminReportsView(model: AdminReportsModel(moderation: MockModerationService()))
    }
    .previewEnvironment()
    .preferredColorScheme(.dark)
}
