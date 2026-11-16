import SwiftUI

@main
struct MoteApp: App {
    init() {
        // Receives taps on notifications, so it has to exist before launch
        // finishes: a routine tapped while Mote was closed is delivered then.
        _ = AlarmCenter.shared
    }

    var body: some Scene {
        WindowGroup {
            CanvasView()
        }
    }
}
