import SwiftUI

struct AeroTabs: View {
  private enum Destination: Hashable {
    case home, drills, momentum, settings
  }

  var store: AeroStore
  var profile: PlayerProfile
  @State private var destination: Destination = .home
  @State private var drillsPath: [DrillID] = []
  @State private var tourStep: AeroTourStep = .welcome
  @State private var isTourPresented = false
  @Namespace private var drillTransition
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .body) private var tourHeight = 218.0

  var body: some View {
    TabView(selection: $destination) {
      Tab("Home", systemImage: "house.fill", value: .home) {
        NavigationStack {
          HomeView(profile: profile, sessions: store.sessions) { show(.drills) }
        }
      }
      Tab("Drills", systemImage: "soccerball", value: .drills) {
        NavigationStack(path: $drillsPath) {
          DrillsView(store: store, transition: drillTransition)
            .navigationDestination(for: DrillID.self) { id in
              if let drill = DrillDefinition.catalog.first(where: { $0.id == id }) {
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
      Tab("Momentum", systemImage: "chart.xyaxis.line", value: .momentum) {
        NavigationStack {
          MomentumView(sessions: store.sessions)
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

  private var settings: some View {
    SettingsView(store: store) {
      showTour(.welcome)
      isTourPresented = true
    }
  }

  private func show(_ tab: Destination) {
    if tab == .drills { drillsPath.removeAll() }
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
    case .momentum:
      show(.momentum)
    case .welcome, .overall, .attributes:
      show(.home)
    }
  }
}
