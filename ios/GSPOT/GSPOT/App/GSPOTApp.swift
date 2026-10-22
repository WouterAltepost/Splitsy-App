import SwiftUI

@main
struct GSPOTApp: App {
    @State private var environment = AppEnvironment.live()

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let screen = DebugLaunchScreen.requested {
                    screen.view(environment: environment)
                } else {
                    RootView()
                }
                #else
                RootView()
                #endif
            }
            .environment(environment)
        }
    }
}
