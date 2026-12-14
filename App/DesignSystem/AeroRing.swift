import SwiftUI

extension Attribute {
  @MainActor var tint: Color {
    switch self {
    case .passing: Color(red: 0.16, green: 0.57, blue: 0.58)
    case .shooting: AeroTheme.actionFill
    case .ballControl: Color(red: 0.52, green: 0.44, blue: 0.80)
    case .speed: Color(red: 0.91, green: 0.59, blue: 0.15)
    case .weakFoot: Color(red: 0.25, green: 0.51, blue: 0.83)
    case .physical: Color(red: 0.75, green: 0.34, blue: 0.49)
    }
  }
}

struct AeroRing: View {
  let progress: Double
  let tint: Color
  let lineWidth: CGFloat

  var body: some View {
    ZStack {
      Circle().stroke(tint.opacity(0.16), lineWidth: lineWidth)
      Circle()
        .trim(from: 0, to: min(1, max(0, progress)))
        .stroke(tint.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
    .padding(lineWidth / 2)
    .aspectRatio(1, contentMode: .fit)
    .accessibilityHidden(true)
  }
}
