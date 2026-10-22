#if DEBUG
import SwiftUI

/// Opens one screen directly at launch, so screens can be checked in the Simulator without Xcode previews.
///
///     xcrun simctl launch booted com.altepost.GSPOT -GSPOTScreen gallery
///
/// Values: `gallery`, `debug`, `scan`.
enum DebugLaunchScreen: String {
    case gallery, debug, scan

    static var requested: DebugLaunchScreen? {
        UserDefaults.standard.string(forKey: "GSPOTScreen").flatMap(DebugLaunchScreen.init(rawValue:))
    }

    @ViewBuilder
    func view(environment: AppEnvironment) -> some View {
        Group {
            switch self {
            case .gallery:
                NavigationStack { ComponentGalleryView() }
            case .debug:
                NavigationStack { DebugSettingsView(model: DebugSettingsModel(health: environment.health)) }
            case .scan:
                ScanPlaceholderView()
            }
        }
        .preferredColorScheme(.dark)
    }
}
#endif
