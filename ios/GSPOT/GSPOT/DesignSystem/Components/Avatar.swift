import SwiftUI

/// A circle with the person's photo, or initials on one of the 8 preset colors until there is one (or while it
/// loads). Winners get a gold ring.
struct Avatar: View {
    enum Size: CGFloat, CaseIterable {
        case xs = 24
        case s = 32
        case m = 44
        case l = 72
        case xl = 104
    }

    let name: String
    let color: AvatarColor
    /// Key in the `avatars` bucket.
    var photoPath: String? = nil
    var size: Size = .m
    var showsWinnerRing = false

    /// Optional, so the component also works where no environment is injected (the gallery).
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(\.displayScale) private var displayScale
    @State private var photo: UIImage?

    var body: some View {
        Circle()
            .fill(color.color)
            .overlay {
                Text(Self.initials(from: name))
                    .font(.system(size: size.rawValue * 0.4, weight: .semibold, design: .rounded))
                    .foregroundStyle(.stout)
                    .minimumScaleFactor(0.5)
            }
            .overlay {
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .clipShape(Circle())
                        .transition(.opacity)
                }
            }
            .frame(width: size.rawValue, height: size.rawValue)
            .padding(showsWinnerRing ? ringWidth + 2 : 0)
            .overlay {
                if showsWinnerRing {
                    Circle().strokeBorder(.gold, lineWidth: ringWidth)
                }
            }
            .animation(Motion.quick, value: photo != nil)
            .task(id: photoPath) { await loadPhoto() }
            // A photo reported by this user disappears at once.
            .onChange(of: environment?.contentFilter.hidesPhoto(photoPath) ?? false) { _, hidden in
                if hidden { photo = nil }
            }
            .accessibilityElement()
            .accessibilityLabel(showsWinnerRing ? "\(name), winner" : name)
    }

    private var ringWidth: CGFloat { max(2, size.rawValue / 18) }

    private func loadPhoto() async {
        guard let photoPath, let photos = environment?.photos,
              environment?.contentFilter.hidesPhoto(photoPath) != true else {
            photo = nil
            return
        }
        // Decoded at the size it's drawn, but never tiny, so a cached avatar serves every size well enough.
        let pixels = max(Size.l.rawValue, size.rawValue) * displayScale
        photo = try? await photos.image(bucket: .avatars, path: photoPath, maxPixelSize: pixels)
    }

    static func initials(from name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        let letters = words.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

#Preview {
    HStack(spacing: Spacing.m) {
        ForEach(Avatar.Size.allCases, id: \.self) { size in
            Avatar(name: "Wouter Altepost", color: .clay, size: size)
        }
        Avatar(name: "Sam", color: .gold, photoPath: "preview/photo.jpg", size: .l, showsWinnerRing: true)
    }
    .padding(Spacing.screen)
    .screenBackground()
    .previewEnvironment()
}
