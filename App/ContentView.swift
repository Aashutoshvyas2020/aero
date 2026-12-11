import SwiftUI

struct ContentView: View {
  @AppStorage(AeroAppearance.storageKey) private var appearance = AeroAppearance.light
  @State private var startup: Result<AeroStore, Error>?
  @State private var setupCompletions = 0

  var body: some View {
    ZStack {
      AeroTheme.background.ignoresSafeArea()
      switch startup {
      case .success(let store):
        if let profile = store.profile {
          AeroTabs(store: store, profile: profile)
        } else {
          OnboardingView { profile in
            try store.saveProfile(profile)
            setupCompletions += 1
          } onRestore: { data in
            try store.importData(data)
            setupCompletions += 1
          }
        }
      case .failure:
        ContentUnavailableView {
          Label("Aero couldn’t open", systemImage: "exclamationmark.triangle")
        } description: {
          Text("Your saved records weren’t erased. Try opening Aero again.")
        } actions: {
          Button("Try Again", action: openStore)
            .buttonStyle(.bordered)
        }
      case nil:
        ProgressView("Opening Aero…")
      }
    }
    .sensoryFeedback(.success, trigger: setupCompletions)
    .preferredColorScheme(appearance.colorScheme)
    .task {
      if startup == nil { openStore() }
    }
  }

  private func openStore() {
    startup = Result { try AeroStore() }
  }
}