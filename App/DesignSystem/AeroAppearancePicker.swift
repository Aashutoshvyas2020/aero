import SwiftUI

struct AeroAppearancePicker: View {
  var compact = false
  @AppStorage(AeroAppearance.storageKey) private var appearance = AeroAppearance.light

  var body: some View {
    if compact {
      Menu {
        picker
      } label: {
        Label("Appearance", systemImage: appearance.symbol)
          .labelStyle(.iconOnly)
          .font(.title3.weight(.semibold))
          .foregroundStyle(AeroTheme.text)
          .frame(width: 48, height: 48)
          .contentShape(.circle)
          .glassEffect(.regular.interactive(), in: .circle)
      }
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .accessibilityValue(Text(appearance.title))
    } else {
      picker
        .pickerStyle(.menu)
    }
  }

  private var picker: some View {
    Picker("Appearance", selection: $appearance) {
      ForEach(AeroAppearance.allCases, id: \.self) { option in
        Label(option.title, systemImage: option.symbol).tag(option)
      }
    }
  }
}

// Keep the existing light appearance until the player picks a different mode.
enum AeroAppearance: String, CaseIterable {
  case light, dark, system

  static let storageKey = "aeroAppearance"

  var colorScheme: ColorScheme? {
    switch self {
    case .light: .light
    case .dark: .dark
    case .system: nil
    }
  }

  var title: LocalizedStringKey {
    switch self {
    case .light: "Light"
    case .dark: "Dark"
    case .system: "System"
    }
  }

  var symbol: String {
    switch self {
    case .light: "sun.max"
    case .dark: "moon.fill"
    case .system: "circle.lefthalf.filled"
    }
  }
}
