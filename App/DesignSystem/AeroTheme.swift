import SwiftUI

@MainActor
enum AeroTheme {
  static let background = Color("AeroBackground")
  static let surface = Color("AeroSurface")
  static let elevated = Color("AeroElevated")
  static let border = Color("AeroBorder")
  static let text = Color("AeroText")
  static let muted = Color("AeroMuted")
  static let ink = Color(red: 37 / 255, green: 35 / 255, blue: 33 / 255)
  static let paper = Color(red: 1, green: 252 / 255, blue: 246 / 255)
  static let accent = Color.accentColor
  static let actionFill = Color(red: 1, green: 99 / 255, blue: 71 / 255)
  static let gutter: CGFloat = 20
  static let cardInset: CGFloat = 18
  static let cardRadius: CGFloat = 18
  static let controlRadius: CGFloat = 14

  static func display(_ style: Font.TextStyle = .largeTitle) -> Font {
    .system(style, weight: style == .largeTitle ? .bold : .semibold)
  }

  static func body(_ style: Font.TextStyle = .body, weight: Font.Weight = .regular) -> Font {
    .system(style, weight: weight)
  }
}

extension View {
  @MainActor
  func aeroCard() -> some View {
    self
      .padding(AeroTheme.cardInset)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(AeroTheme.surface, in: .rect(cornerRadius: AeroTheme.cardRadius))
  }
}

struct AeroButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(AeroTheme.body(.headline, weight: .semibold))
      .multilineTextAlignment(.center)
      .foregroundStyle(isEnabled ? AeroTheme.ink : AeroTheme.muted)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, minHeight: 52)
      .background(isEnabled ? AeroTheme.actionFill : AeroTheme.elevated, in: .rect(cornerRadius: AeroTheme.controlRadius))
      .contentShape(.rect(cornerRadius: AeroTheme.controlRadius))
      .opacity(configuration.isPressed ? 0.82 : 1)
  }
}
