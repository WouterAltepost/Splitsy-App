import SwiftUI

/// The map's filters in one place: pour quality first, then what the bar has. Changes apply to the map live;
/// "Show N bars" just closes the sheet. Bars nobody has tagged yet hide while a feature filter is on.
struct MapFiltersSheet: View {
    let model: MapModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    section("Pour") {
                        FilterRow(
                            title: "Top rated",
                            detail: "Pour rating \(Bar.topRatedThreshold.formatted(.number.precision(.fractionLength(0)))) or higher",
                            systemImage: "star",
                            isOn: model.topRatedOnly,
                            action: model.toggleTopRated
                        )
                        Rectangle().fill(.hairline).frame(height: 1)
                        FilterRow(
                            title: "Favourites",
                            detail: model.favorites.ids.isEmpty
                                ? "Tap the heart on a bar to save it"
                                : "Only the bars you saved with the heart",
                            systemImage: "heart",
                            isOn: model.favoritesOnly,
                            action: model.toggleFavoritesOnly
                        )
                    }
                    section("At the bar") {
                        ForEach(Array(BarFeature.allCases.enumerated()), id: \.element) { index, feature in
                            if index > 0 { Rectangle().fill(.hairline).frame(height: 1) }
                            FilterRow(
                                title: feature.label,
                                detail: feature.filterDetail,
                                systemImage: feature.systemImage,
                                isOn: model.isOn(feature)
                            ) { model.toggle(feature) }
                        }
                    }
                    Text("Bars nobody has tagged yet are hidden while these are on. Been somewhere? Tag it on the bar's page.")
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                        .padding(.horizontal, Spacing.xxs)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.s)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: Spacing.s) {
                PrimaryButton(showTitle) { dismiss() }
                    .padding(.horizontal, Spacing.screen)
                    .padding(.bottom, Spacing.s)
            }
            .screenBackground()
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Reset", action: model.clearFilters)
                        .disabled(!model.hasFilters)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityLabel("Done")
                }
            }
        }
        .animation(Motion.respecting(reduceMotion, Motion.quick), value: model.activeFilterCount)
        .sensoryFeedback(Haptics.selection, trigger: model.activeFilterCount)
        // Tall enough for every filter and the button on a regular iPhone, with the map still peeking out above.
        .presentationDetents([.fraction(0.78), .large])
        .presentationBackground(Color.surfaceRaised)
    }

    private var showTitle: String {
        guard model.hasFilters else { return "Show all bars" }
        let count = model.matchingBarsInView
        return count == 1 ? "Show 1 bar" : "Show \(count) bars"
    }

    private func section(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .textCase(.uppercase)
                .padding(.horizontal, Spacing.xxs)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { rows() }
                .padding(.horizontal, Spacing.m)
                .background(.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.hairline, lineWidth: 1)
                }
        }
    }
}

/// One filter: icon, name, a short line, and a switch. The whole row toggles.
private struct FilterRow: View {
    let title: String
    let detail: String
    let systemImage: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in action() })) {
            HStack(spacing: Spacing.s) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isOn ? Color.gold : Color.foamMuted)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .textStyle(.body)
                        .foregroundStyle(.foam)
                    Text(detail)
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                }
            }
        }
        .tint(.gold)
        .padding(.vertical, Spacing.s)
        .accessibilityHint(detail)
    }
}

/// The map's Filters button: a labelled glass pill, filled with the count when filters are on.
struct FiltersButton: View {
    let activeCount: Int
    let action: () -> Void

    private var shape: Capsule { Capsule() }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.callout.weight(.semibold))
                Text("Filters")
                if activeCount > 0 {
                    Text("\(activeCount)")
                        .textStyle(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.foam)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(.stout, in: Circle())
                        .contentTransition(.numericText(value: Double(activeCount)))
                }
            }
            .textStyle(.callout)
            .foregroundStyle(activeCount > 0 ? Color.stout : Color.foam)
            .padding(.leading, Spacing.s)
            .padding(.trailing, activeCount > 0 ? Spacing.xs : Spacing.s)
            .frame(minHeight: Spacing.minTouchTarget - 8)
            .background { if activeCount > 0 { shape.fill(.foam) } }
            .modifier(GlassUnlessFilled(isFilled: activeCount > 0))
            .contentShape(shape)
            .frame(minHeight: Spacing.minTouchTarget)
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: activeCount)
        .accessibilityLabel(activeCount > 0 ? "Filters, \(activeCount) on" : "Filters")
    }
}

private struct GlassUnlessFilled: ViewModifier {
    let isFilled: Bool

    func body(content: Content) -> some View {
        if isFilled {
            content
        } else {
            content.glassEffect(.regular.interactive(), in: Capsule())
        }
    }
}

#Preview("Filters") {
    @Previewable @State var model = MapModel(barService: MockBarService(), location: MockLocationService(permission: .allowed))
    Color.stout
        .sheet(isPresented: .constant(true)) { MapFiltersSheet(model: model) }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("Button") {
    VStack(spacing: Spacing.m) {
        FiltersButton(activeCount: 0) {}
        FiltersButton(activeCount: 2) {}
    }
    .padding()
    .screenBackground()
    .preferredColorScheme(.dark)
}
