import SwiftUI
import UIKit

/// A picked photo waiting to be framed.
struct CropRequest: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Frame a profile photo before it's set (feedback round 7): pinch to zoom, drag to move, inside the circle the
/// avatar shows. Choose renders exactly the square around the circle, so PhotoService's own centre crop changes
/// nothing. Without moving anything it's the old centre crop.
struct PhotoCropView: View {
    let image: UIImage
    let onCancel: () -> Void
    let onChoose: (UIImage) -> Void

    @State private var zoom: CGFloat = 1
    @State private var zoomAtStart: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var offsetAtStart: CGSize = .zero

    private static let maxZoom: CGFloat = 6
    /// The longest side of the result, in pixels.
    private static let outputSide: CGFloat = 1080

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let side = max(min(proxy.size.width, proxy.size.height) - Spacing.screen * 2, 120)
                let fit = fillScale(side: side)
                let shown = CGSize(width: image.size.width * fit * zoom, height: image.size.height * fit * zoom)

                ZStack {
                    Color.black.ignoresSafeArea()

                    Image(uiImage: image)
                        .resizable()
                        .frame(width: shown.width, height: shown.height)
                        .offset(offset)

                    // Dim everything outside the circle.
                    Rectangle()
                        .fill(Color.black.opacity(0.62))
                        .reverseMask { Circle().frame(width: side, height: side) }
                        .allowsHitTesting(false)
                    Circle()
                        .strokeBorder(Color.foam.opacity(0.9), lineWidth: 1.5)
                        .frame(width: side, height: side)
                        .allowsHitTesting(false)
                    Text("Pinch to zoom, drag to move")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .offset(y: side / 2 + Spacing.l)
                        .allowsHitTesting(false)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(Rectangle())
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            zoom = min(max(zoomAtStart * value.magnification, 1), Self.maxZoom)
                            offset = clamped(offset, side: side)
                        }
                        .onEnded { _ in
                            zoomAtStart = zoom
                            offsetAtStart = offset
                        }
                        .simultaneously(with: DragGesture()
                            .onChanged { value in
                                offset = clamped(CGSize(width: offsetAtStart.width + value.translation.width,
                                                        height: offsetAtStart.height + value.translation.height), side: side)
                            }
                            .onEnded { _ in offsetAtStart = offset })
                )
                .onTapGesture(count: 2) {
                    withAnimation(Motion.quick) {
                        zoom = 1
                        zoomAtStart = 1
                        offset = .zero
                        offsetAtStart = .zero
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Choose") { onChoose(render(side: side)) }
                            .fontWeight(.semibold)
                    }
                }
            }
            .navigationTitle("Move and zoom")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    /// The scale at which the photo just covers the circle.
    private func fillScale(side: CGFloat) -> CGFloat {
        guard image.size.width > 0, image.size.height > 0 else { return 1 }
        return max(side / image.size.width, side / image.size.height)
    }

    /// Keeps the photo covering the whole circle.
    private func clamped(_ proposed: CGSize, side: CGFloat) -> CGSize {
        let scale = fillScale(side: side) * zoom
        let maxX = max((image.size.width * scale - side) / 2, 0)
        let maxY = max((image.size.height * scale - side) / 2, 0)
        return CGSize(width: min(max(proposed.width, -maxX), maxX), height: min(max(proposed.height, -maxY), maxY))
    }

    /// The square around the circle, in the photo's own pixels, at most `outputSide` wide.
    private func render(side: CGFloat) -> UIImage {
        let scale = fillScale(side: side) * zoom
        // The circle's top-left corner in the photo's point space.
        let originX = (image.size.width * scale - side) / 2 - offset.width
        let originY = (image.size.height * scale - side) / 2 - offset.height
        let cropSide = side / scale
        let pixels = min(cropSide * image.scale, Self.outputSide)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: pixels, height: pixels), format: format)
        let factor = pixels / cropSide
        return renderer.image { _ in
            image.draw(in: CGRect(x: -originX / scale * factor, y: -originY / scale * factor,
                                  width: image.size.width * factor, height: image.size.height * factor))
        }
    }
}

private extension View {
    /// Cuts `shape` out of this view.
    func reverseMask<Mask: View>(@ViewBuilder _ mask: () -> Mask) -> some View {
        self.mask {
            Rectangle()
                .overlay { mask().blendMode(.destinationOut) }
                .compositingGroup()
        }
    }
}

extension View {
    /// Shows `PhotoCropView` for a picked photo; `onChoose` gets the framed square.
    func photoCropper(_ request: Binding<CropRequest?>, onChoose: @escaping (UIImage) -> Void) -> some View {
        fullScreenCover(item: request) { item in
            PhotoCropView(image: item.image) {
                request.wrappedValue = nil
            } onChoose: { cropped in
                request.wrappedValue = nil
                onChoose(cropped)
            }
        }
    }
}

#Preview {
    PhotoCropView(image: UIImage(systemName: "person.crop.square.fill")!.withTintColor(.orange), onCancel: {}, onChoose: { _ in })
}
