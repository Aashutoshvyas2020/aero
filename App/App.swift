import SwiftUI

@main
struct AeroApp: App {
  var body: some Scene {
    WindowGroup {
      ContentView()
        .tint(AeroTheme.accent)
        .font(AeroTheme.body())
    }
  }
}
