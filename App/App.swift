import SwiftUI

@main
struct AeroApp: App {
  init() {
    VisionClip.clearInterruptedRecordings()
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
        .tint(AeroTheme.accent)
        .font(AeroTheme.body())
    }
  }
}
