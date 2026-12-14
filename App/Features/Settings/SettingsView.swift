import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
  let store: AeroStore
  let replayTour: () -> Void
  @State private var reminders = ReminderSettings()
  @State private var feedbackDraft = ""

  var body: some View {
    Form {
      Section {
        NavigationLink {
          EditProfileView(store: store)
        } label: {
          Label("Edit Profile", systemImage: "person.crop.circle")
        }
      }
      .listRowBackground(AeroTheme.surface)

      Section {
        AeroAppearancePicker()
      }
      .listRowBackground(AeroTheme.surface)

      SettingsReminderSection(settings: reminders)
      SettingsDataSection(store: store, reminders: reminders)

      Section("Help") {
        NavigationLink {
          AeroSupportView(feedbackDraft: $feedbackDraft)
        } label: {
          Label("Get Help", systemImage: "questionmark.circle")
        }
        NavigationLink {
          AeroFeedbackView(message: $feedbackDraft)
        } label: {
          Label("Write Feedback", systemImage: "text.bubble")
        }
        Button(action: replayTour) {
          Label("Replay App Tour", systemImage: "play.rectangle")
        }
      }
      .listRowBackground(AeroTheme.surface)

      Section("About & Legal") {
        NavigationLink {
          AeroAboutView()
        } label: {
          Label("About Aero", systemImage: "info.circle")
        }
        NavigationLink {
          AeroLegalView(document: .terms)
        } label: {
          Label("Terms of Service", systemImage: "text.document")
        }
        NavigationLink {
          AeroLegalView(document: .privacy)
        } label: {
          Label("Privacy Policy", systemImage: "lock.shield")
        }
      }
      .listRowBackground(AeroTheme.surface)
    }
    .aeroSettingsForm()
    .navigationTitle("Settings")
  }
}

private struct AeroAboutView: View {
  var body: some View {
    Form {
      Section {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
          LabeledContent("Version", value: version)
        }
      }
      .listRowBackground(AeroTheme.surface)
      Section("Your Data") {
        Text("Train without an account or internet connection. Aero doesn’t sync your profile or drill history. Export a backup to keep a copy.")
      }
      .listRowBackground(AeroTheme.surface)
    }
    .aeroSettingsForm()
    .navigationTitle("About Aero")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct AeroSupportView: View {
  @Binding var feedbackDraft: String

  var body: some View {
    Form {
      Section("Record a Drill") {
        Text("Open a drill in the library to see instructions and log an attempt. To edit or delete an attempt, open it in the drill’s history.")
      }
      .listRowBackground(AeroTheme.surface)
      Section("Position Fit") {
        Text("Home shows what’s left to assess. Use one timing method for both sprints. Finish all 11 drills to compare positions. Choose a focus in Train without changing your preferred position.")
        Text("Progress keeps scores with the model that produced them. For older logs without scores, Aero reconstructs your progress from saved attempts.")
      }
      .listRowBackground(AeroTheme.surface)
      Section("Keep Your Records") {
        Text("Export a backup before you change phones or delete Aero. Importing a backup replaces your current profile and drill history.")
      }
      .listRowBackground(AeroTheme.surface)
      Section("Fix Reminders") {
        Text("Turn on Daily Reminder in Aero. If notifications are off, allow them in iPhone Settings first. To change an active reminder, pick a time and tap Save New Time.")
      }
      .listRowBackground(AeroTheme.surface)
      Section {
        NavigationLink {
          AeroFeedbackView(message: $feedbackDraft)
        } label: {
          Label("Write Feedback", systemImage: "text.bubble")
        }
      }
      .listRowBackground(AeroTheme.surface)
    }
    .aeroSettingsForm()
    .navigationTitle("Help")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct AeroFeedbackView: View {
  @Binding var message: String
  @State private var copied = false

  var body: some View {
    Form {
      Section {
        TextEditor(text: $message)
          .scrollContentBackground(.hidden)
          .frame(minHeight: 140)
          .accessibilityLabel("Feedback draft")
          .onChange(of: message) { copied = false }
      } header: {
        Text("Your Draft")
      } footer: {
        Text("Aero doesn’t send your draft or attach training data.")
      }
      .listRowBackground(AeroTheme.surface)

      Section {
        Button {
          UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: message]],
            options: [.localOnly: true]
          )
          copied = true
        } label: {
          if copied {
            Label("Message Copied", systemImage: "checkmark")
          } else {
            Label("Copy Message", systemImage: "document")
          }
        }
        ShareLink(item: message) { Label("Share Message", systemImage: "square.and.arrow.up") }
      }
      .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      .listRowBackground(AeroTheme.surface)
    }
    .aeroSettingsForm()
    .navigationTitle("Write Feedback")
    .navigationBarTitleDisplayMode(.inline)
  }
}

extension View {
  @MainActor
  func aeroSettingsForm() -> some View {
    self
      .scrollContentBackground(.hidden)
      .background(AeroTheme.background.ignoresSafeArea())
  }
}
