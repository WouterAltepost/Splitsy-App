import SwiftUI

@main
struct GSPOTApp: App {
    @State private var environment: AppEnvironment
    @State private var session: SessionModel

    init() {
        let environment = AppEnvironment.live()
        _environment = State(initialValue: environment)
        _session = State(initialValue: SessionModel(
            auth: environment.auth, profiles: environment.profiles, store: environment.store, reminders: environment.reminders
        ))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let screen = DebugLaunchScreen.requested {
                    screen.view()
                } else {
                    root
                }
                #else
                root
                #endif
            }
            .environment(environment)
        }
    }

    private var root: some View {
        RootView()
            .environment(session)
            .task { await session.run() }
            .onOpenURL { session.open($0) }
    }
}
