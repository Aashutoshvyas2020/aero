import SwiftUI

struct EditProfileView: View {
  let store: AeroStore
  private let originalProfile: PlayerProfile
  private let originalBirthYear: String

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var profile: PlayerProfile
  @State private var birthYear: String
  @State private var showingError = false
  @State private var errorMessage = ""
  @State private var confirmingDiscard = false

  init(store: AeroStore) {
    self.store = store
    let profile = store.profile ?? PlayerProfile()
    let birthYear = profile.birthYear == 0 ? "" : String(profile.birthYear)
    originalProfile = profile
    originalBirthYear = birthYear
    _profile = State(initialValue: profile)
    _birthYear = State(initialValue: birthYear)
  }

  var body: some View {
    Form {
      Section {
        ProfileDetailsFields(name: $profile.name, position: $profile.position, gender: $profile.gender)
      }
      .listRowBackground(AeroTheme.surface)
      Section {
        ProfileBirthFields(month: $profile.birthMonth, year: $birthYear)
      }
      .listRowBackground(AeroTheme.surface)
    }
    .font(AeroTheme.body())
    .foregroundStyle(AeroTheme.text)
    .aeroSettingsForm()
    .scrollDismissesKeyboard(.interactively)
    .tint(AeroTheme.accent)
    .navigationTitle("Edit Profile")
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(hasChanges)
    .toolbar {
      if hasChanges {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { confirmingDiscard = true }
        }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("Save", action: save)
      }
    }
    .alert("Discard profile changes?", isPresented: $confirmingDiscard) {
      Button("Discard Changes", role: .destructive) { dismiss() }
      Button("Keep Editing", role: .cancel) {}
    }
    .alert("Couldn’t save your profile", isPresented: $showingError) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(errorMessage)
    }
  }

  private var hasChanges: Bool {
    profile != originalProfile || birthYear != originalBirthYear
  }

  private func save() {
    do {
      var updatedProfile = profile
      updatedProfile.birthYear = parseBirthYear(birthYear, locale: locale)
      try store.saveProfile(updatedProfile)
      dismiss()
    } catch {
      errorMessage = error.localizedDescription
      showingError = true
    }
  }
}

struct ProfileBirthFields: View {
  @Binding var month: Int
  @Binding var year: String
  @Environment(\.locale) private var locale
  @FocusState private var yearFocused: Bool

  var body: some View {
    let months = monthNames
    Group {
      Picker("Birth month", selection: $month) {
        Text("Select a month").tag(0)
        ForEach(1...12, id: \.self) { month in
          Text(months[month - 1]).tag(month)
        }
      }
      LabeledContent("Birth year") {
        TextField("Birth year", text: $year, prompt: Text(verbatim: ""))
          .textFieldStyle(.roundedBorder)
          .multilineTextAlignment(.trailing)
          .keyboardType(.numberPad)
          .focused($yearFocused)
          .submitLabel(.done)
          .onSubmit { yearFocused = false }
          .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
              if yearFocused {
                Spacer()
                Button("Done") { yearFocused = false }
              }
            }
          }
      }
    }
  }

  private var monthNames: [String] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = locale
    return calendar.standaloneMonthSymbols
  }
}

struct ProfileDetailsFields: View {
  @Binding var name: String
  @Binding var position: PlayingPosition?
  @Binding var gender: PlayerGender?
  @FocusState private var nameFocused: Bool

  var body: some View {
    Group {
      LabeledContent("Player name") {
        TextField("Player name", text: $name, prompt: Text("Name or nickname"))
          .multilineTextAlignment(.trailing)
          .textContentType(.nickname)
          .textInputAutocapitalization(.words)
          .autocorrectionDisabled()
          .focused($nameFocused)
          .submitLabel(.done)
          .onSubmit { nameFocused = false }
      }
      Picker("Position (optional)", selection: $position) {
        Text("Not set").tag(PlayingPosition?.none)
        ForEach(PlayingPosition.allCases) { position in
          Text(position.title).tag(Optional(position))
        }
      }
      Picker("Gender (optional)", selection: $gender) {
        Text("Not set").tag(PlayerGender?.none)
        ForEach(PlayerGender.allCases) { gender in
          Text(gender.title).tag(Optional(gender))
        }
      }
    }
  }
}

func parseBirthYear(_ text: String, locale: Locale) -> Int {
  (try? Int(text, format: .number.locale(locale).grouping(.never), lenient: false)) ?? 0
}
