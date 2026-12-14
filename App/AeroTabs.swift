import SwiftUI

struct AeroTabs: View {
  private enum Destination: Hashable {
    case home, training, drills, momentum, settings
  }

  var store: AeroStore
  var profile: PlayerProfile
  @State private var destination: Destination = .home
  @State private var drillsPath: [DrillID] = []
  @State private var trainingPath: [DrillID] = []
  @Binding var active: TrainingRun?
  @AppStorage(TrainingObjective.storageKey) private var objective = TrainingObjective.current
  @AppStorage(TrainingRun.storageKey) private var savedRun: Data?
  @Environment(\.calendar) private var calendar
  @State private var tourStep: AeroTourStep = .welcome
  @State private var isTourPresented = false
  @Namespace private var drillTransition
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .body) private var tourHeight = 218.0

  var body: some View {
    TimelineView(DashboardDaySchedule(calendar: calendar)) { _ in
      let now = Date.now
      let rating = AeroRating(profile: profile, sessions: store.sessions, asOf: now)
      let run = savedRun.flatMap { try? JSONDecoder().decode(TrainingRun.self, from: $0) }
      let plan = run?.plan(for: rating) ?? WeeklyPlanner.recommended(
        profile: profile, rating: rating, sessions: store.sessions, objective: objective, date: now, calendar: calendar
      )
      tabs(rating: rating, date: now, run: run, plan: plan)
    }
    .fullScreenCover(item: $active) { run in
      TrainingRunView(store: store, profile: profile, run: run)
    }
  }

  private func tabs(rating: AeroRating, date: Date, run: TrainingRun?, plan: [RecommendedDrill]) -> some View {
    let history = store.history
    return TabView(selection: $destination) {
      Tab("Home", systemImage: "house.fill", value: .home) {
        NavigationStack {
          HomeView(store: store, profile: profile, rating: rating, date: date, history: history, plan: plan,
                   inProgress: run != nil, openTraining: { show(.training) }, openDrills: { show(.drills) })
            .navigationDestination(for: PositionRole.self) { role in
              PositionDetailView(role: role, rating: rating)
            }
            .navigationDestination(for: DrillID.self, destination: detail)
        }
      }
      Tab("Train", systemImage: "figure.soccer", value: .training) {
        NavigationStack(path: $trainingPath) {
          TrainingPlanView(store: store, rating: rating, plan: plan, objective: $objective, inProgress: run != nil,
                           completed: Set(run?.completed(in: store.sessions).map(\.drillID) ?? [])) { selection in
            active = run ?? selection
          }
          .navigationTitle("Training")
          .navigationDestination(for: DrillID.self, destination: detail)
        }
      }
      Tab("Drills", systemImage: "soccerball", value: .drills) {
        NavigationStack(path: $drillsPath) {
          DrillsView(store: store, transition: drillTransition)
            .navigationDestination(for: DrillID.self) { id in
              if let drill = DashboardCatalog.byID[id] {
                let detail = DrillDetailView(drill: drill, store: store)
                if reduceMotion || isTourPresented {
                  detail
                } else {
                  detail.navigationTransition(.zoom(sourceID: id, in: drillTransition))
                }
              }
            }
        }
      }
      Tab("Progress", systemImage: "chart.xyaxis.line", value: .momentum) {
        NavigationStack {
          MomentumView(store: store, history: history, preferred: profile.position?.role)
            .navigationDestination(for: DrillID.self, destination: detail)
        }
      }
      Tab("Settings", systemImage: "gearshape.fill", value: .settings) {
        NavigationStack {
          settings
        }
      }
    }
    .sensoryFeedback(.selection, trigger: destination)
    .sheet(isPresented: $isTourPresented, onDismiss: { show(.home) }) {
      AeroTourCard(step: tourStep) {
        if let next = tourStep.next {
          showTour(next)
        } else {
          isTourPresented = false
        }
      } close: {
        isTourPresented = false
      }
      .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(tourHeight), .large])
      .presentationDragIndicator(.visible)
      .presentationBackground(AeroTheme.surface)
    }
  }

  @ViewBuilder private func detail(_ id: DrillID) -> some View {
    if let drill = DashboardCatalog.byID[id] { DrillDetailView(drill: drill, store: store) }
  }

  private var settings: some View {
    SettingsView(store: store) {
      showTour(.welcome)
      isTourPresented = true
    }
  }

  private func show(_ tab: Destination) {
    if tab == .drills { drillsPath.removeAll() }
    if tab == .training { trainingPath.removeAll() }
    destination = tab
  }

  private func showTour(_ step: AeroTourStep) {
    tourStep = step
    switch step {
    case .library:
      show(.drills)
    case .logging:
      show(.drills)
      drillsPath = [.sprint10]
    case .training:
      show(.training)
    case .momentum:
      show(.momentum)
    case .welcome, .overall, .attributes:
      show(.home)
    }
  }
}
