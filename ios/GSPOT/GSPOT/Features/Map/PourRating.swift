import SwiftUI

/// The bar's pour rating (average out of 10 and how many people rated), plus your own.
struct PourRatingCard: View {
    let average: Double?
    let count: Int
    let myRating: Int?
    let onRate: () -> Void

    var body: some View {
        Card {
            HStack(alignment: .center, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Pour rating")
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                    if let average, count > 0 {
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
                            Text(average, format: .number.precision(.fractionLength(1)))
                                .textStyle(.display)
                                .foregroundStyle(.foam)
                                .monospacedDigit()
                                .contentTransition(.numericText(value: average))
                            Text("/10")
                                .textStyle(.callout)
                                .foregroundStyle(.foamMuted)
                        }
                        Text(count == 1 ? "1 rating" : "\(count) ratings")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                    } else {
                        Text("No ratings yet")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Text("How good is the pint here?")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(accessibilityText)

                Spacer(minLength: Spacing.xs)

                Button(action: onRate) {
                    VStack(spacing: 2) {
                        if let myRating {
                            Text("\(myRating)")
                                .textStyle(.scoreSmall)
                                .foregroundStyle(.stout)
                            Text("You")
                                .textStyle(.caption)
                                .foregroundStyle(.stout.opacity(0.7))
                        } else {
                            Image(systemName: "star")
                                .font(.headline)
                                .foregroundStyle(.stout)
                            Text("Rate")
                                .textStyle(.caption)
                                .foregroundStyle(.stout)
                        }
                    }
                    .frame(width: 64, height: 56)
                    .background(.foam, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(myRating.map { "Your rating: \($0) out of 10. Change it" } ?? "Rate the pour here")
            }
        }
    }

    private var accessibilityText: String {
        guard let average, count > 0 else { return "No pour ratings yet" }
        return "Pour rating \(average.formatted(.number.precision(.fractionLength(1)))) out of 10, from \(count) \(count == 1 ? "rating" : "ratings")"
    }
}

/// "How's the pint here?": pick 1 to 10, save, or remove your rating.
struct RatePourSheet: View {
    let model: BarDetailModel

    @Environment(\.dismiss) private var dismiss
    @State private var selection: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("How's the pint here?")
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                Text("Rate the pour at \(model.bar.name): the head, the taste, the glass. 10 is as good as it gets.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }

            Grid(horizontalSpacing: Spacing.xs, verticalSpacing: Spacing.xs) {
                ForEach([1, 6], id: \.self) { start in
                    GridRow {
                        ForEach(start..<start + 5, id: \.self) { value in
                            RatingButton(value: value, isSelected: selection == value) { selection = value }
                        }
                    }
                }
            }
            .sensoryFeedback(Haptics.rsvp, trigger: selection)

            if let error = model.ratingError {
                ErrorBanner(message: error)
            }

            VStack(spacing: Spacing.xs) {
                PrimaryButton(model.myRating == nil ? "Save rating" : "Update rating", isLoading: model.isSavingRating) {
                    guard let selection else { return }
                    Task { if await model.rate(selection) { dismiss() } }
                }
                .disabled(selection == nil || selection == model.myRating)

                if model.myRating != nil {
                    DestructiveButton("Remove my rating") {
                        Task { if await model.clearRating() { dismiss() } }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.l)
        .padding(.bottom, Spacing.m)
        .onAppear { selection = model.myRating }
        .presentationDetents([.height(model.myRating == nil ? 380 : 430)])
        // Stout rather than the raised sheet fill, so the disabled Save button keeps its shape.
        .presentationBackground(Color.stout)
        .presentationDragIndicator(.visible)
    }
}

private struct RatingButton: View {
    let value: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(value)")
                .textStyle(.scoreSmall)
                .foregroundStyle(isSelected ? Color.stout : Color.foam)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    isSelected ? Color.foam : Color.surface,
                    in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .strokeBorder(.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: isSelected)
        .accessibilityLabel("\(value) out of 10")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("Card") {
    VStack(spacing: Spacing.m) {
        PourRatingCard(average: 8.6, count: 14, myRating: 9) {}
        PourRatingCard(average: nil, count: 0, myRating: nil) {}
    }
    .padding(Spacing.screen)
    .screenBackground()
    .preferredColorScheme(.dark)
}

#Preview("Picker") {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            RatePourSheet(model: BarDetailModel(bar: Bar.samples[0], barService: MockBarService()))
        }
        .preferredColorScheme(.dark)
}
