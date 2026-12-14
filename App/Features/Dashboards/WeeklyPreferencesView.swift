import SwiftUI

struct WeeklyPreferencesView: View {
  let store: AeroStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.calendar) private var calendar
  @State private var preferences: WeeklyPreferences
  @State private var minuteText: String
  @State private var showingError = false
  @State private var errorMessage = ""

  init(store: AeroStore) {
    self.store = store
    let preferences = store.profile?.weekly ?? WeeklyPreferences()
    _preferences = State(initialValue: preferences)
    _minuteText = State(initialValue: String(preferences.minutes))
  }

  var body: some View {
    Form {
      Section("Training days") {
        Text("Choose days that leave room to recover between sessions.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
        HStack(spacing: 6) {
          ForEach(1...7, id: \.self) { weekday in
            let selected = preferences.weekdays.contains(weekday)
            Button {
              guard selected ? preferences.weekdays.count > 1 : true else { return }
              if selected { preferences.weekdays.remove(weekday) }
              else { preferences.weekdays.insert(weekday) }
            } label: {
              Text(calendar.shortWeekdaySymbols[weekday - 1])
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? AeroTheme.ink : AeroTheme.text)
                .background(selected ? AeroTheme.actionFill : AeroTheme.elevated, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(calendar.weekdaySymbols[weekday - 1])
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(selected && preferences.weekdays.count == 1 ? "At least one training day is required." : "")
          }
        }
        .sensoryFeedback(.selection, trigger: preferences.weekdays)
      }

      Section("Session time") {
        Picker("Preset", selection: presetBinding) {
          Text("15 min").tag(15)
          Text("30 min").tag(30)
          Text("45 min").tag(45)
          Text("60 min").tag(60)
          Text("90 min").tag(90)
          Text("Manual").tag(0)
        }
        TextField("Minutes (15–120)", text: $minuteText)
          .keyboardType(.numberPad)
          .accessibilityLabel("Session length in minutes")
          .onChange(of: minuteText) { _, value in
            guard let minutes = Int(value), (15...120).contains(minutes) else { return }
            preferences.minutes = minutes
          }
        Text("Session time includes all drills in your plan.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
        if Int(minuteText).map({ (15...120).contains($0) }) != true {
          Text("Enter a whole number from 15 to 120.")
            .font(.footnote)
            .foregroundStyle(.red)
        }
      }

      Section("Training intensity") {
        Picker("Intensity", selection: $preferences.intensity) {
          ForEach(TrainingIntensity.allCases) { intensity in
            Text(intensity.title).tag(intensity)
          }
        }
        Text(preferences.intensity.detail)
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }

      Section("Equipment you have") {
        ForEach(TrainingEquipment.allCases) { item in
          Toggle(item.title, isOn: equipmentBinding(item))
        }
        Text("Drills that need unavailable equipment stay out of your plan. Add equipment later to unlock more options.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }

      Section {
        Text("Your weekly plan stays available even when no drill matches your time or equipment.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }
    }
    .scrollContentBackground(.hidden)
    .background(AeroTheme.background)
    .foregroundStyle(AeroTheme.text)
    .navigationTitle("Weekly plan")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") { save() }
          .disabled(Int(minuteText).map { !(15...120).contains($0) } ?? true)
      }
    }
    .alert("Couldn’t save weekly plan", isPresented: $showingError) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(errorMessage)
    }
  }

  private var presetBinding: Binding<Int> {
    Binding(
      get: { [15, 30, 45, 60, 90].contains(preferences.minutes) ? preferences.minutes : 0 },
      set: { value in
        guard value != 0 else { return }
        preferences.minutes = value
        minuteText = String(value)
      }
    )
  }

  private func equipmentBinding(_ item: TrainingEquipment) -> Binding<Bool> {
    Binding(
      get: { preferences.equipment.contains(item) },
      set: { enabled in
        if enabled { preferences.equipment.insert(item) }
        else { preferences.equipment.remove(item) }
      }
    )
  }

  private func save() {
    guard preferences.isValid, let current = store.profile else { return }
    var updated = current
    preferences.overrides.removeAll { $0.date < calendar.startOfDay(for: .now) }
    updated.weekly = preferences
    do {
      try store.saveProfile(updated)
      dismiss()
    } catch {
      errorMessage = error.localizedDescription
      showingError = true
    }
  }
}
