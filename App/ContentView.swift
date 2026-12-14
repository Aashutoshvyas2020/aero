import SwiftUI

struct ContentView: View {
  @AppStorage(AeroAppearance.storageKey) private var appearance = AeroAppearance.light
  @State private var startup: Result<AeroStore, Error>?
  @State private var setupCompletions = 0
  @State private var activeRun: TrainingRun?

  var body: some View {
    ZStack {
      AeroTheme.background.ignoresSafeArea()
      switch startup {
      case .success(let store):
        if let profile = store.profile {
          AeroTabs(store: store, profile: profile, active: $activeRun)
        } else {
          OnboardingView { profile, firstRun in
            try store.saveProfile(profile)
            activeRun = firstRun
            setupCompletions += 1
          } onRestore: { data in
            try store.importData(data)
            UserDefaults.standard.removeObject(forKey: TrainingRun.storageKey)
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
      if startup == nil {
        VisionClip.clearInterruptedRecordings()
        openStore()
      }
    }
  }

  private func openStore() {
    startup = Result { try AeroStore() }
  }
}