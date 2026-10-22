import SwiftUI

/// The 4 pt spacing scale.
enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48

    /// Horizontal padding between screen edges and content.
    static let screen: CGFloat = 16
    /// Minimum size of anything tappable.
    static let minTouchTarget: CGFloat = 44
}

/// Corner radii. Always use with `style: .continuous`.
enum Radius {
    static let chip: CGFloat = 12
    static let button: CGFloat = 16
    static let card: CGFloat = 20
    static let hero: CGFloat = 28
}

extension View {
    /// Fills the screen with the stout background, edge to edge.
    func screenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.stout.ignoresSafeArea())
    }
}
