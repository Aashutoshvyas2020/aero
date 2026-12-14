import SwiftUI

struct AeroTourCard: View {
  var step: AeroTourStep
  var advance: () -> Void
  var close: () -> Void
  @AccessibilityFocusState private var headingIsFocused: Bool

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Text("\(step.rawValue) of \(AeroTourStep.allCases.count)")
            .font(.footnote.monospacedDigit())
            .foregroundStyle(AeroTheme.muted)
          Spacer()
          Button("Skip Tour", action: close)
            .frame(minHeight: 44)
        }
        Text(step.title)
          .font(AeroTheme.display(.title))
          .accessibilityAddTraits(.isHeader)
          .accessibilityFocused($headingIsFocused)
      }
      .padding(AeroTheme.gutter)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Button(step.next == nil ? "Finish Tour" : "Next", action: advance)
        .buttonStyle(AeroButtonStyle())
        .padding(.horizontal, AeroTheme.gutter)
        .padding(.vertical, 10)
        .background(AeroTheme.surface)
    }
    .foregroundStyle(AeroTheme.text)
    .onChange(of: step, initial: true) { _, _ in headingIsFocused = true }
  }

}

enum AeroTourStep: Int, CaseIterable {
  case welcome = 1, library, logging, overall, attributes, training, momentum

  var next: Self? { Self(rawValue: rawValue + 1) }

  var title: LocalizedStringKey {
    switch self {
    case .welcome: "Home"
    case .library: "Drills"
    case .logging: "Log Attempt"
    case .overall: "Estimated OVR"
    case .attributes: "Attributes"
    case .training: "Your Training Plan"
    case .momentum: "Progress"
    }
  }
}
