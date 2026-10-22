import SwiftUI

/// A scan photo loaded through a signed URL. Shows a skeleton while loading and a quiet placeholder on failure.
/// `overlay` is laid exactly over the fitted image, so normalized lines land in the right place.
struct RemoteScanPhoto<Overlay: View>: View {
    let scan: Scan
    let service: any ScanService
    var contentMode: ContentMode = .fit
    @ViewBuilder var overlay: Overlay

    @State private var url: URL?
    @State private var failed = false

    var body: some View {
        Group {
            if let url, url.scheme == "about" {
                // Mock services: draw the sample pint instead of a real photo.
                fitted(Image(uiImage: SamplePintImage.uiImage).resizable())
            } else if let url {
                AsyncImage(url: url, transaction: Transaction(animation: Motion.standard)) { phase in
                    switch phase {
                    case .success(let image): fitted(image.resizable())
                    case .failure: placeholder(systemImage: "photo")
                    case .empty: loading
                    @unknown default: placeholder(systemImage: "photo")
                    }
                }
            } else if failed {
                placeholder(systemImage: "photo")
            } else {
                loading
            }
        }
        .task(id: scan.id) {
            do {
                url = try await service.signedURL(for: scan)
            } catch {
                failed = true
            }
        }
    }

    @ViewBuilder
    private func fitted(_ image: Image) -> some View {
        switch contentMode {
        case .fit:
            image.scaledToFit().overlay { overlay }
        case .fill:
            image.scaledToFill()
        }
    }

    private var loading: some View {
        Color.surfaceRaised
            .shimmer(tint: .foam, intensity: 0.08, period: 1.6)
            .aspectRatio(3 / 4, contentMode: .fit)
            .accessibilityLabel("Loading photo")
    }

    private func placeholder(systemImage: String) -> some View {
        ZStack {
            Color.surfaceRaised
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.foamFaint)
        }
        .accessibilityLabel("Photo unavailable")
    }
}

extension RemoteScanPhoto where Overlay == EmptyView {
    init(scan: Scan, service: any ScanService, contentMode: ContentMode = .fit) {
        self.init(scan: scan, service: service, contentMode: contentMode) { EmptyView() }
    }
}

/// One scan: photo with the lines, score, tier, message, bar and time (SPEC 4.8).
struct ScanDetailView: View {
    let scan: Scan
    let service: any ScanService

    #if DEBUG
    @State private var showsMeasurements = false
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                photo
                summary
                details
                #if DEBUG
                debugSection
                #endif
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
        }
        .screenBackground()
        .navigationTitle(scan.bar?.name ?? "Split")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var photo: some View {
        RemoteScanPhoto(scan: scan, service: service) {
            if let lines = scan.overlayLines {
                ScanPhotoOverlay(targetY: lines.target, measuredY: lines.measured, debugMeasurements: debugOverlay)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 240)
        .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
    }

    private var debugOverlay: OverlayMeasurements? {
        #if DEBUG
        showsMeasurements ? scan.measurements?.overlay : nil
        #else
        nil
        #endif
    }

    private var summary: some View {
        HStack(alignment: .center, spacing: Spacing.m) {
            if let score = scan.score, let tier = scan.tier {
                Text(score, format: .number)
                    .textStyle(.scoreHuge)
                    .foregroundStyle(tier.color)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    HStack(spacing: Spacing.xs) {
                        TierLabel(tier: tier)
                        if scan.isUnbranded { NoGBadge() }
                    }
                    if let message = ScanCopy.message(for: scan) {
                        Text(message)
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                }
            } else {
                Text(scan.status == .rejected ? ScanCopy.rejection(for: scan).title : "Not scored")
                    .textStyle(.title)
                    .foregroundStyle(.foam)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var details: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label(scan.bar?.name ?? "Not at a bar", systemImage: scan.atBar ? "mappin.and.ellipse" : "mappin.slash")
                Label {
                    Text(scan.createdAt, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                } icon: {
                    Image(systemName: "clock")
                }
                if !scan.atBar {
                    Label(ScanCopy.notAtBar, systemImage: "info.circle")
                        .foregroundStyle(.foamMuted)
                }
            }
            .textStyle(.callout)
            .foregroundStyle(.foam)
            .symbolRenderingMode(.hierarchical)
        }
    }

    #if DEBUG
    private var debugSection: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Toggle("Show measurements", isOn: $showsMeasurements.animation(Motion.quick))
                .textStyle(.headline)
                .foregroundStyle(.foam)
                .tint(.gold)
            if showsMeasurements {
                Text(rawJSON)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.foamMuted)
                    .textSelection(.enabled)
                    .padding(Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.surface, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            }
        }
    }

    private var rawJSON: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let body = ["measurements": AnyEncodable(scan.measurements), "offset_ratio": AnyEncodable(scan.offsetRatio), "model": AnyEncodable(scan.model)]
        return (try? encoder.encode(body)).flatMap { String(data: $0, encoding: .utf8) } ?? "No measurements"
    }
    #endif
}

#if DEBUG
private struct AnyEncodable: Encodable {
    let value: any Encodable
    init(_ value: (any Encodable)?) { self.value = value ?? Optional<String>.none }
    func encode(to encoder: any Encoder) throws { try value.encode(to: encoder) }
}
#endif

#Preview("Scored") {
    NavigationStack {
        ScanDetailView(scan: .sample(), service: MockScanService())
    }
    .preferredColorScheme(.dark)
}

#Preview("No-G, not at a bar") {
    NavigationStack {
        ScanDetailView(scan: .sample(score: 48, tier: .decent, direction: .below, offsetRatio: 0.46, mode: .unbranded, atBar: false), service: MockScanService())
    }
    .preferredColorScheme(.dark)
}
