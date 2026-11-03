#if DEBUG
import PhotosUI
#endif
import SwiftUI

/// The full-screen scanner. One view per `ScanModel.Phase`; the camera or the photo sits behind all of them.
struct ScanFlowView: View {
    @State private var model: ScanModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: ScanModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            backdrop
            content
                .transition(.opacity)
        }
        .overlay(alignment: .top) { topBar }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.phase)
        .sensoryFeedback(Haptics.shutter, trigger: model.shutterCount)
        .task { await model.start() }
        .onDisappear { model.stop() }
        .sheet(isPresented: $model.isBarPickerPresented) {
            BarPickerSheet(
                model: BarPickerModel(barService: model.barService, location: model.lastLocation),
                current: model.barChoice,
                onChoose: model.choose
            )
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
    }

    // MARK: Backdrop

    @ViewBuilder
    private var backdrop: some View {
        if model.phase.hasPhoto, let blurred = model.photoBackdrop {
            // The photo itself, blurred and darkened, instead of black bars around it.
            // Hosted in an overlay so the fill-scaled image can't grow the layout.
            Color.clear
                .overlay {
                    Image(uiImage: blurred)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 40, opaque: true)
                        .overlay(Color.stout.opacity(0.45))
                }
                .clipped()
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .transition(.opacity)
        }
        if model.phase.showsPlainPhoto, let photo = model.photo {
            ScanPhotoStage(image: photo, dimmed: model.phase != .preview)
        } else if [.idle, .capturing].contains(model.phase), !model.cameraUnavailable {
            ScanViewfinder { CameraPreview(session: model.camera.session) }
        }
    }

    // MARK: Phases

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .starting:
            ProgressView().tint(.foam)
        case .primer:
            CameraPrimerView { Task { await model.requestCamera() } }
        case .cameraDenied:
            EmptyState(
                systemImage: "camera.badge.ellipsis",
                title: "Camera is off",
                message: "Turn on camera access for Splitsy in Settings to photograph your pint.",
                actionTitle: "Open Settings"
            ) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .screenBackground()
        case .idle, .capturing:
            CaptureOverlay(model: model)
        case .preview:
            PreviewControls(model: model)
        case .uploading, .analysing:
            if let photo = model.photo {
                // Same layout as the result screen: photo on top, words below it, never over the pint.
                VStack(spacing: Spacing.m) {
                    ScanPhotoStage(image: photo, dimmed: false) { PintLoader(pintBox: model.pintBox) { Color.clear } }
                        .padding(.top, Spacing.xxl)
                    PintLoaderCaption()
                        .frame(minHeight: 120, alignment: .top)
                        .padding(.top, Spacing.s)
                }
                .padding(.bottom, Spacing.s)
            }
        case .result(let scan, let display):
            if let photo = model.photo {
                ScanResultView(scan: scan, display: display, photo: photo, onDone: { dismiss() })
            }
        case .rejected(let scan):
            RejectedView(scan: scan, onRetake: { Task { await model.retake() } }, onClose: { dismiss() })
        case .failed(let error):
            FailedView(error: error, onRetry: { Task { await model.retry() } }, onRetake: { Task { await model.retake() } })
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: Spacing.s) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.foam)
                    .frame(width: Spacing.minTouchTarget, height: Spacing.minTouchTarget)
                    .contentShape(Circle())
            }
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel("Close scanner")

            Spacer(minLength: 0)

            if [.idle, .capturing, .preview].contains(model.phase) {
                Chip(barChipTitle, systemImage: barChipIcon, style: .glass) { model.isBarPickerPresented = true }
                    .accessibilityHint("Choose the bar you're at")
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.xs)
    }

    private var barChipTitle: String {
        switch model.barChoice {
        case .locating: "Finding your bar…"
        case .bar(let bar): "At: \(bar.name)"
        case .notAtBar: "Not at a bar"
        }
    }

    private var barChipIcon: String {
        model.barChoice == .notAtBar ? "mappin.slash" : "mappin.and.ellipse"
    }
}

/// Shows the photo fitted to the screen, rounded, with an optional overlay laid exactly over the image.
struct ScanPhotoStage<Overlay: View>: View {
    let image: UIImage
    var dimmed = false
    @ViewBuilder var overlay: Overlay

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .overlay { overlay }
            .overlay { if dimmed { Color.stout.opacity(0.5) } }
            .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
            .padding(.horizontal, Spacing.xs)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("Your photo")
    }
}

/// The live camera, framed exactly where `ScanPhotoStage` will show the photo: the same 3:4 shape as the
/// capture (portrait 4:3 sensor), the same padding and corners. What you frame is what gets scored, and
/// nothing jumps when the shutter fires. A glass-shaped guide asks for a pint that fills the frame.
struct ScanViewfinder<Feed: View>: View {
    @ViewBuilder var feed: Feed

    /// Width over height of a portrait photo from the back camera.
    static var photoAspectRatio: CGFloat { 3.0 / 4.0 }

    var body: some View {
        Color.clear
            .aspectRatio(Self.photoAspectRatio, contentMode: .fit)
            .overlay { feed }
            .overlay { guide }
            .overlay(alignment: .top) { hint }
            .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
            .padding(.horizontal, Spacing.xs)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var guide: some View {
        GeometryReader { proxy in
            let height = proxy.size.height * 0.8
            TulipGlass()
                .stroke(Color.foam.opacity(0.5), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 6]))
                .frame(width: height * TulipGlass.aspectRatio, height: height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: proxy.size.height * 0.03)
        }
        .accessibilityHidden(true)
    }

    private var hint: some View {
        Text("Fill the frame with the whole glass and the G")
            .textStyle(.callout)
            .foregroundStyle(.foam)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xs)
            .glassEffect(.regular, in: Capsule())
            .padding(.top, Spacing.s)
            .padding(.horizontal, Spacing.s)
    }
}

extension ScanPhotoStage where Overlay == EmptyView {
    init(image: UIImage, dimmed: Bool = false) {
        self.init(image: image, dimmed: dimmed) { EmptyView() }
    }
}

// MARK: - Capture

private struct CaptureOverlay: View {
    let model: ScanModel
    #if DEBUG
    @State private var pickedItem: PhotosPickerItem?
    #endif

    var body: some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            if model.cameraUnavailable {
                EmptyState(
                    systemImage: "camera",
                    title: "No camera here",
                    message: libraryHint
                )
                .frame(maxHeight: 260)
            }
            Spacer()
            if let error = model.captureError {
                ErrorBanner(message: error)
                    .padding(.horizontal, Spacing.screen)
            }
            HStack {
                libraryButton.frame(width: 64)
                Spacer()
                ShutterButton(model: model)
                Spacer()
                Color.clear.frame(width: 64, height: 1)
            }
            .padding(.horizontal, Spacing.xl)
            .padding(.bottom, Spacing.l)
        }
    }

    private var libraryHint: String {
        #if DEBUG
        "Pick a photo of a pint from the library to test scoring."
        #else
        "Scanning needs a device with a camera."
        #endif
    }

    @ViewBuilder
    private var libraryButton: some View {
        #if DEBUG
        PhotosPicker(selection: $pickedItem, matching: .images) {
            Image(systemName: "photo.on.rectangle")
                .font(.title3)
                .foregroundStyle(.foam)
                .frame(width: 52, height: 52)
                .contentShape(Circle())
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .accessibilityLabel("Pick from library (debug)")
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    model.usePickedPhoto(image)
                }
                pickedItem = nil
            }
        }
        #else
        Color.clear.frame(width: 52, height: 52)
        #endif
    }
}

private struct ShutterButton: View {
    let model: ScanModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let coolingDown = model.isCoolingDown(at: context.date)
            Group {
                if model.isNightlyLimitReached {
                    limitLabel("That's it for tonight")
                } else if coolingDown, let until = model.cooldownUntil {
                    VStack(spacing: Spacing.xs) {
                        CountdownText(target: until, prefix: "Next scan in", endedText: "Ready")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                            .padding(.horizontal, Spacing.m)
                            .padding(.vertical, Spacing.xs)
                            .frame(minHeight: 52)
                            .glassEffect(.regular, in: Capsule())
                        Text("Cooldown after each scored split")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    Button {
                        Task { await model.shutter() }
                    } label: {
                        ZStack {
                            Circle().strokeBorder(Color.foam, lineWidth: 4)
                            Circle().fill(Color.foam).padding(8)
                            if model.phase == .capturing {
                                ProgressView().tint(.stout)
                            }
                        }
                        .frame(width: 78, height: 78)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.phase != .idle || model.cameraUnavailable)
                    .opacity(model.cameraUnavailable ? 0.35 : 1)
                    .accessibilityLabel("Take photo")
                }
            }
            .frame(minHeight: 78)
        }
    }

    private func limitLabel(_ text: String) -> some View {
        Text(text)
            .textStyle(.headline)
            .foregroundStyle(.foamMuted)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.xs)
            .frame(minHeight: 52)
            .glassEffect(.regular, in: Capsule())
    }
}

// MARK: - Preview

private struct PreviewControls: View {
    let model: ScanModel

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: Spacing.s) {
            Spacer()
            if model.barChoice == .notAtBar {
                Label("Not at a bar: this scan won't count for the leaderboard.", systemImage: "info.circle")
                    .textStyle(.callout)
                    .foregroundStyle(.foam)
                    .padding(Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            }
            buttonLayout {
                SecondaryButton("Retake", systemImage: "arrow.counterclockwise") {
                    Task { await model.retake() }
                }
                PrimaryButton("Use photo", systemImage: "checkmark") {
                    Task { await model.use() }
                }
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.bottom, Spacing.m)
    }

    /// Side by side, stacked at accessibility text sizes.
    private var buttonLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.s))
            : AnyLayout(HStackLayout(spacing: Spacing.s))
    }
}

// MARK: - Rejected and failed

private struct RejectedView: View {
    let scan: Scan
    let onRetake: () -> Void
    let onClose: () -> Void

    @State private var hasAppeared = false

    var body: some View {
        let copy = ScanCopy.rejection(for: scan)
        ScrollView {
            Card {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Label(copy.title, systemImage: "exclamationmark.circle")
                        .textStyle(.title)
                        .foregroundStyle(.foam)
                    Text(copy.message)
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.xxl)
        }
        // Sits at the bottom above the buttons while it fits, scrolls at large text sizes.
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .safeAreaInset(edge: .bottom, spacing: Spacing.s) {
            VStack(spacing: Spacing.s) {
                PrimaryButton("Retake", systemImage: "camera", action: onRetake)
                Button("Close", action: onClose)
                    .textStyle(.headline)
                    .foregroundStyle(.foamMuted)
                    .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.s)
        }
        .sensoryFeedback(Haptics.rejection, trigger: hasAppeared) { _, appeared in appeared }
        .onAppear { hasAppeared = true }
    }
}

private struct FailedView: View {
    let error: ScanServiceError
    let onRetry: () -> Void
    let onRetake: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s) {
            Spacer()
            ErrorBanner(message: error.errorDescription ?? "Something went wrong.")
            PrimaryButton("Try again", systemImage: "arrow.clockwise", action: onRetry)
            Button("Retake", action: onRetake)
                .textStyle(.headline)
                .foregroundStyle(.foamMuted)
                .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.bottom, Spacing.s)
    }
}
