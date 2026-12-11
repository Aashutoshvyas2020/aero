import SwiftUI

enum AeroLegalDocument: String, Identifiable {
  case terms, privacy

  var id: Self { self }

  var title: LocalizedStringKey {
    switch self {
    case .terms: "Terms of Service"
    case .privacy: "Privacy Policy"
    }
  }
}

struct AeroLegalView: View {
  let document: AeroLegalDocument

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        switch document {
        case .terms:
          LegalSection(
            title: "Using Aero",
            text: "Aero is a personal soccer practice log. It helps you follow drill instructions, record your own attempts, and review your training. Drill results describe those attempts, not how you’ll perform in a match."
          )
          LegalSection(
            title: "Train safely",
            text: "Choose drills and equipment that suit your ability and surroundings. Check that your training space is clear. Stop if you feel pain or unwell. Aero’s drills are practice guidance, not medical advice."
          )
          LegalSection(
            title: "Keeping your records",
            text: "Aero keeps your profile and results on this device. Export a copy in Settings if you want to keep your records when you change devices or remove the app."
          )
        case .privacy:
          LegalSection(
            title: "What stays on your device",
            text: "Aero stores your player name, birth month and year, any position or gender you enter, and the drill results and notes you save. Aero also stores your settings. Aero has no accounts, analytics, advertising, or server processing. It does not sync your records."
          )
          LegalSection(
            title: "Training reminders",
            text: "If you turn on reminders and allow notifications, this device schedules and delivers them. You can turn them off in Settings."
          )
          LegalSection(
            title: "Backups you control",
            text: "An Aero export can contain your profile and training history. Aero creates it only when you ask and reads a backup only when you select a file to import. If you save an export with a file provider or share it, that copy is outside Aero’s control."
          )
          LegalSection(
            title: "Removing your information",
            text: "Edit your profile or delete all local data in Settings. You can also delete individual drill attempts. Deleting local data does not delete any backups you saved elsewhere."
          )
        }
      }
      .padding(AeroTheme.gutter)
      .frame(maxWidth: 560, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle(Text(document.title))
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct LegalSection: View {
  let title: LocalizedStringKey
  let text: LocalizedStringKey

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title)
        .font(.headline)
        .foregroundStyle(AeroTheme.text)
        .accessibilityAddTraits(.isHeader)
      Text(text)
        .font(AeroTheme.body())
        .foregroundStyle(AeroTheme.text)
        .lineSpacing(4)
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}
