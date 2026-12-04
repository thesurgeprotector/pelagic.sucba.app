import SwiftUI
import PelagicKit

@main
struct PelagicApp: App {
    @State private var environment = AppEnvironment.live()

    var body: some Scene {
        WindowGroup {
            LogbookView()
                .environment(environment)
                .environment(environment.entitlements)
        }
    }
}
