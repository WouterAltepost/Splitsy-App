import CoreText
import PhotosUI
import SwiftUI

/// The scanner, as the Scan tab (or full screen in debug screens). One view per `ScanModel.Phase`; the camera
/// or the photo sits behind all of them.
struct ScanFlowView: View {
    @State private var model: ScanModel
    /// Only runs while the camera is live.
    @State private var level = DeviceLevel()
    /// Leaves the scanner: back to the previous tab. Without one, dismisses the cover it's shown in.
    private let onClose: (() -> Void)?
    /// False while the Scan tab is in the background: the scanner stays mounted (so the tab opens instantly)
    /// but the camera and the level are off.
    private let isActive: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: ScanModel, isActive: Bool = true, onClose: (() -> Void)? = nil) {
        _model = State(initialValue: model)
        self.isActive = isActive
        self.onClose = onClose
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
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
        // A scan still being scored keeps its model when you come back to the tab: only the feed restarts.
        .task(id: isActive) {
            if isActive {
                await model.appear()
            } else {
                model.stop()
            }
        }
        .onDisappear {
            model.stop()
            level.stop()
        }
        .onChange(of: isActive && [.idle, .capturing].contains(model.phase), initial: true) { _, isLive in
            if isLive { level.start() } else { level.stop() }
        }
        .sheet(isPresented: $model.isBarPickerPresented) {
            BarPickerSheet(
                model: BarPickerModel(barService: model.barService, location: model.lastLocation),
                current: model.barChoice,
                onChoose: model.choose
            )
        }
        // The tab bar makes room while a photo is on screen (review, scoring, result).
        .toolbarVisibility(model.phase.hasPhoto ? .hidden : .visible, for: .tabBar)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.phase.hasPhoto)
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
            ScanViewfinder(level: level) {
                // On screen right away; the feed fades in once the session runs (no spinner, no pop).
                CameraPreview(camera: model.camera)
                    .opacity(model.isCameraLive ? 1 : 0)
                    .animation(Motion.respecting(reduceMotion, Motion.quick), value: model.isCameraLive)
            }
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
                .overlay {
                    if model.isGuideTipVisible {
                        ScanGuideTip(onDismiss: model.dismissGuideTip)
                            .transition(.opacity)
                    }
                }
                .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.isGuideTipVisible)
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
                ScanResultView(scan: scan, display: display, photo: photo, onDone: close) {
                    VStack(spacing: Spacing.s) {
                        if model.myCrews.count >= 2 {
                            CrewChoiceMenu(
                                crews: model.myCrews,
                                selection: model.resultCrew,
                                isSaving: model.isSavingCrew,
                                error: model.crewError
                            ) { crewId in
                                Task { await model.chooseCrew(crewId) }
                            }
                        }
                        // The pause, shown right away (feedback round 7), so the camera's timer is no surprise.
                        if let until = model.cooldownUntil, until > .now {
                            Label {
                                CountdownText(target: until, prefix: "Next scan in", endedText: "You can scan again")
                            } icon: {
                                Image(systemName: "timer")
                            }
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                        }
                    }
                }
            }
        case .rejected(let scan):
            RejectedView(scan: scan, onRetake: { Task { await model.retake() } }, onClose: close)
        case .failed(let error):
            FailedView(error: error, onRetry: { Task { await model.retry() } }, onRetake: { Task { await model.retake() } })
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: Spacing.s) {
            Button(action: close) {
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
/// nothing jumps when the shutter fires.
///
/// The guide makes every photo the same: a glass outline to fill (sets the distance), the letter G where the
/// glass's own G must sit, at about its real size (sets the height; feedback round 7, replacing phase 11's box),
/// and a level that turns the outline and the G green when the phone is upright (sets the angle). Drawing the G
/// is Wouter's call of 23 Nov 2026, an exception to the brand rule (CLAUDE.md).
struct ScanViewfinder<Feed: View>: View {
    /// Nil when there's no motion sensor (Simulator): the level is hidden and the hint stays generic.
    var level: DeviceLevel?
    @ViewBuilder var feed: Feed

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Width over height of a portrait photo from the back camera.
    static var photoAspectRatio: CGFloat { 3.0 / 4.0 }
    /// The glass outline's height as a share of the frame, and how far it sits below the middle.
    static var glassHeightShare: CGFloat { 0.8 }
    static var glassOffsetShare: CGFloat { 0.03 }
    /// Where the G's middle sits on a real tulip pint, from the rim (0) to the base (1).
    /// Measured on scored photos: rim 0.13, base 0.88, G 0.418 to 0.462 of the image height.
    static var gCenterInGlass: CGFloat { 0.4 }
    /// The target G's height as a share of the glass: a real G is about 6% (0.044 of 0.75), a touch bigger to aim at.
    static var gHeightInGlass: CGFloat { 0.075 }

    private var isLevel: Bool { level?.isLevel ?? false }

    var body: some View {
        Color.clear
            .aspectRatio(Self.photoAspectRatio, contentMode: .fit)
            .overlay { feed }
            .overlay { guide }
            .overlay(alignment: .top) { hint }
            .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
            .padding(.horizontal, Spacing.xs)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Motion.respecting(reduceMotion, Motion.quick), value: isLevel)
            .sensoryFeedback(Haptics.selection, trigger: isLevel) { _, new in new }
    }

    private var guideColor: Color { isLevel ? .scanFrame : Color.foam.opacity(0.55) }

    private var guide: some View {
        GeometryReader { proxy in
            let frameHeight = proxy.size.height
            let glassHeight = frameHeight * Self.glassHeightShare
            let glassWidth = glassHeight * TulipGlass.aspectRatio
            let glassTop = (frameHeight - glassHeight) / 2 + frameHeight * Self.glassOffsetShare
            let gY = glassTop + glassHeight * Self.gCenterInGlass
            let gHeight = glassHeight * Self.gHeightInGlass

            ZStack {
                TulipGlass()
                    .stroke(guideColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: isLevel ? [] : [8, 6]))
                    .frame(width: glassWidth, height: glassHeight)
                    .position(x: proxy.size.width / 2, y: glassTop + glassHeight / 2)

                // The target: the glass's own G goes on top of this one.
                TargetG()
                    .fill(targetColor.opacity(0.12))
                    .overlay { TargetG().stroke(targetColor, style: StrokeStyle(lineWidth: 2, lineJoin: .round)) }
                    .frame(width: gHeight * TargetG.aspectRatio, height: gHeight)
                    .position(x: proxy.size.width / 2, y: gY)

                Text("Put the G here")
                    .textStyle(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.stout)
                    .padding(.horizontal, Spacing.xs)
                    .padding(.vertical, 2)
                    .background(targetColor, in: Capsule())
                    .fixedSize()
                    .position(x: proxy.size.width / 2, y: gY + gHeight / 2 + Spacing.m)
            }
        }
        .accessibilityHidden(true)
    }

    private var targetColor: Color { isLevel ? .scanFrame : .gold }

    private var hintText: String {
        isLevel ? "Good. Line up the G" : "Hold your phone upright"
    }

    /// The level sits in the hint itself, so nothing covers the glass.
    private var hint: some View {
        HStack(spacing: Spacing.xs) {
            if let reading = level?.reading {
                LevelBubble(reading: reading, isLevel: isLevel)
            } else {
                Image(systemName: "iphone")
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityHidden(true)
            }
            Text(hintText)
                .contentTransition(.opacity)
        }
        .textStyle(.callout)
        .foregroundStyle(.foam)
        .multilineTextAlignment(.leading)
        .padding(.leading, level?.reading == nil ? Spacing.s : Spacing.xs)
        .padding(.trailing, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .glassEffect(.regular, in: Capsule())
        .padding(.top, Spacing.s)
        .padding(.horizontal, Spacing.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level?.reading == nil
            ? "Hold your phone upright with the whole glass in the outline, and put the G on your glass on the G on screen"
            : "\(isLevel ? "Phone is upright." : "Phone is tilted.") \(hintText). Put the G on your glass on the G on screen.")
    }
}

/// The letter G as a shape, from a heavy serif face (feedback round 7, Wouter 23 Nov 2026): the scanner's target.
/// Built once from the font's glyph outline and fitted into the rect, so it strokes and fills like any shape.
nonisolated struct TargetG: Shape {
    /// Width over height of the letter.
    static var aspectRatio: CGFloat { glyph.bounds.width / max(glyph.bounds.height, 1) }

    // Built once and never changed (a CGPath is immutable), so sharing it across threads is safe.
    nonisolated(unsafe) private static let glyph: (path: CGPath, bounds: CGRect) = {
        let base = UIFont.systemFont(ofSize: 200, weight: .black)
        let descriptor = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        let font = UIFont(descriptor: descriptor, size: 200) as CTFont
        var character: UniChar = 0x47 // "G"
        var glyph: CGGlyph = 0
        CTFontGetGlyphsForCharacters(font, &character, &glyph, 1)
        let path = CTFontCreatePathForGlyph(font, glyph, nil) ?? CGPath(rect: .zero, transform: nil)
        return (path, path.boundingBoxOfPath)
    }()

    func path(in rect: CGRect) -> Path {
        let bounds = Self.glyph.bounds
        guard bounds.width > 0, bounds.height > 0 else { return Path() }
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        let width = bounds.width * scale
        let height = bounds.height * scale
        // Glyph space has y going up: flip it, then move the letter's box onto the rect's middle.
        var transform = CGAffineTransform(translationX: rect.midX - width / 2, y: rect.midY + height / 2)
            .scaledBy(x: scale, y: -scale)
            .translatedBy(x: -bounds.minX, y: -bounds.minY)
        guard let fitted = Self.glyph.path.copy(using: &transform) else { return Path() }
        return Path(fitted)
    }
}

/// Shown once, before the first scan (phase 11): how to line up the glass, in three steps.
struct ScanGuideTip: View {
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.stout.opacity(0.72).ignoresSafeArea()
            Card {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Line up your pint")
                        .textStyle(.title)
                        .foregroundStyle(.foam)
                    HStack(alignment: .center, spacing: Spacing.m) {
                        illustration
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            step(1, "Fill the outline with your glass.")
                            step(2, "Put the G printed on your glass on the G.")
                            step(3, "Hold your phone upright: the G turns green.")
                        }
                    }
                    Text("Your score is where the line sits in the G, so line up the G.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    PrimaryButton("Got it", action: onDismiss)
                }
            }
            .padding(.horizontal, Spacing.screen)
        }
        .accessibilityAddTraits(.isModal)
    }

    /// A small glass outline with the target G, as in the viewfinder.
    private var illustration: some View {
        let height: CGFloat = 132
        let width = height * TulipGlass.aspectRatio
        return ZStack {
            TulipGlass()
                .stroke(Color.foam.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [5, 4]))
            TargetG()
                .stroke(Color.scanFrame, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                .frame(width: height * ScanGuideMetrics.gHeightInGlass * 1.6 * TargetG.aspectRatio,
                       height: height * ScanGuideMetrics.gHeightInGlass * 1.6)
                .position(x: width / 2, y: height * ScanGuideMetrics.gCenterInGlass)
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            Text("\(number)")
                .textStyle(.headline)
                .foregroundStyle(.gold)
            Text(text)
                .textStyle(.body)
                .foregroundStyle(.foam)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The viewfinder's guide proportions, for the tip's illustration (the viewfinder is generic over its feed).
private typealias ScanGuideMetrics = ScanViewfinder<EmptyView>

/// A small bubble level: the dot shows where the camera points. Centre it and it turns green.
private struct LevelBubble: View {
    let reading: DeviceLevel.Reading
    let isLevel: Bool

    private static let ring: CGFloat = 30
    private static let dot: CGFloat = 9
    /// Full deflection at about 15° of tilt.
    private static let range = sin(15 * Double.pi / 180)

    var body: some View {
        let reach = (Self.ring - Self.dot) / 2
        let dx = CGFloat(max(-1, min(1, reading.roll / Self.range))) * reach
        let dy = CGFloat(max(-1, min(1, reading.pitch / Self.range))) * reach
        ZStack {
            Circle()
                .strokeBorder(isLevel ? Color.scanFrame : Color.foam.opacity(0.7), lineWidth: 1.5)
            Circle()
                .fill(Color.foam.opacity(0.35))
                .frame(width: 2, height: 2)
            Circle()
                .fill(isLevel ? Color.scanFrame : Color.foam)
                .frame(width: Self.dot, height: Self.dot)
                .offset(x: dx, y: dy)
        }
        .frame(width: Self.ring, height: Self.ring)
        .accessibilityHidden(true)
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
    @State private var pickedItem: PhotosPickerItem?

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
                // The library waits out the pause too (feedback round 7): the server would refuse the photo anyway.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if model.isScoringPaused(at: context.date) || model.isCoolingDown(at: context.date)
                        || model.isNightlyLimitReached {
                        Color.clear.frame(height: 1)
                    } else {
                        libraryButton
                    }
                }
                .frame(width: 64)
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
        "Pick a photo of your pint from your library, taken in the last 12 hours."
    }

    /// A photo from the library, in every build (Wouter, 12 Nov 2026). Since phase 11 only one taken in the last
    /// 12 hours (its date is read from the file, which is why the original is requested); the server also rejects
    /// screenshots and photos of screens.
    private var libraryButton: some View {
        PhotosPicker(selection: $pickedItem, matching: .images, preferredItemEncoding: .current) {
            Image(systemName: "photo.on.rectangle")
                .font(.title3)
                .foregroundStyle(.foam)
                .frame(width: 52, height: 52)
                .contentShape(Circle())
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .accessibilityLabel("Choose a photo from your library")
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task {
                if let picked = await PickedPhoto.scanPhoto(from: item) {
                    model.usePickedPhoto(picked)
                }
                pickedItem = nil
            }
        }
    }
}

private struct ShutterButton: View {
    let model: ScanModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let coolingDown = model.isCoolingDown(at: context.date)
            Group {
                if model.isScoringPaused(at: context.date), let until = model.scoringPausedUntil {
                    VStack(spacing: Spacing.xs) {
                        limitLabel("Scoring is paused")
                        Text("Back on \(until.formatted(.dateTime.day().month(.wide))). Splits made before then still count.")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                } else if model.isNightlyLimitReached {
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
                    .disabled(model.phase != .idle || model.cameraUnavailable || !model.isCameraLive)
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
                Label("Not at a bar: this split counts for rounds, not for bar crowns.", systemImage: "info.circle")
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
