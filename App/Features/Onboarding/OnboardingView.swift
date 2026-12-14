import SwiftUI
import UniformTypeIdentifiers

struct OnboardingView: View {
  let onFinish: (PlayerProfile, TrainingRun?) throws -> Void
  let onRestore: (Data) throws -> Void

  @Environment(\.calendar) private var calendar
  @State private var practiceDays: Set<Int> = []
  @State private var frequency = 1
  @State private var showingYear = false
  @State private var showingSession = false
  @State private var profile = PlayerProfile()
  @State private var birthYear = ""
  @State private var acceptedTerms = false
  @State private var readPrivacy = false
  @State private var choosingBackup = false
  @State private var restoring = false
  @State private var showingError = false
  @State private var errorMessage = ""

  var body: some View {
    NavigationStack {
      PracticeDays(days: $practiceDays, restoring: restoring) {
        frequency = max(1, practiceDays.count)
        showingYear = true
      } restore: {
        choosingBackup = true
      }
      .navigationDestination(isPresented: $showingYear) {
        let goal = PracticeGoal(current: practiceDays, daysPerWeek: frequency, firstWeekday: calendar.firstWeekday)
        PracticeYear(goal: goal, frequency: $frequency) { showingSession = true }
          .navigationDestination(isPresented: $showingSession) {
            OnboardingCreatePlayer(
              profile: $profile, birthYear: $birthYear, acceptedTerms: $acceptedTerms, readPrivacy: $readPrivacy,
              onFinish: { player, start in
                var player = player
                player.weekly = goal.preferences
                try onFinish(player, start ? PracticeGoal.firstSession(for: player, date: .now) : nil)
              },
              onError: showError
            )
          }
      }
    }
    .disabled(restoring)
    .sensoryFeedback(.error, trigger: showingError) { _, presented in presented }
    .fileImporter(isPresented: $choosingBackup, allowedContentTypes: [.json], onCompletion: restore)
    .alert("Couldn’t continue", isPresented: $showingError) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(errorMessage)
    }
  }

  private func restore(_ result: Result<URL, Error>) {
    switch result {
    case .failure(let error):
      showRestoreError(error)
    case .success(let url):
      restoring = true
      Task {
        defer { restoring = false }
        do {
          let data = try await Task.detached(priority: .userInitiated) {
            try AeroDataFile.read(from: url)
          }.value
          try onRestore(data)
        } catch {
          showRestoreError(error)
        }
      }
    }
  }

  private func showRestoreError(_ error: Error) {
    showError(String(localized: "Choose an Aero JSON backup and try again. \(error.localizedDescription)"))
  }

  private func showError(_ message: String) {
    errorMessage = message
    showingError = true
  }
}

private struct PracticeDays: View {
  @Binding var days: Set<Int>
  let restoring: Bool
  let next: () -> Void
  let restore: () -> Void
  @Environment(\.calendar) private var calendar
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            Text(verbatim: "Aero")
              .font(.system(.largeTitle, weight: .black).italic()).tracking(-1.7)
            Spacer()
            AeroAppearancePicker(compact: true)
          }
          Text("How often do you practice?")
            .font(AeroTheme.display()).tracking(-0.8)
            .accessibilityAddTraits(.isHeader)
          AeroKickoffArtwork()
            .frame(height: min(350, max(200, geometry.size.height * 0.36)))
          VStack(alignment: .leading, spacing: 12) {
            Text("Tap the days you usually train.").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: typeSize.isAccessibilitySize ? 4 : 7), spacing: 6) {
              ForEach(0..<7, id: \.self) { offset in
                let index = (calendar.firstWeekday - 1 + offset) % 7
                let day = index + 1
                let selected = days.contains(day)
                Button {
                  if selected { days.remove(day) } else { days.insert(day) }
                } label: {
                  VStack(spacing: 7) {
                    Text(calendar.shortStandaloneWeekdaySymbols[index])
                      .font(.footnote.weight(.semibold)).minimumScaleFactor(0.72).lineLimit(1)
                    Image(systemName: "checkmark").font(.caption.bold()).opacity(selected ? 1 : 0)
                  }
                  .frame(maxWidth: .infinity, minHeight: 64)
                  .foregroundStyle(selected ? AeroTheme.ink : AeroTheme.text)
                  .background(selected ? AeroTheme.actionFill : AeroTheme.surface, in: .rect(cornerRadius: 14))
                  .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.standaloneWeekdaySymbols[index])
                .accessibilityAddTraits(selected ? .isSelected : [])
              }
            }
          }
          VStack(spacing: 8) {
            Button(days.isEmpty ? "I’m just starting" : "See my year", action: next)
              .buttonStyle(AeroButtonStyle())
            Button(action: restore) {
              Label(restoring ? "Restoring Backup…" : "Restore from Backup", systemImage: "arrow.down.document")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .foregroundStyle(AeroTheme.muted)
          }
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(AeroTheme.gutter)
      }
      .defaultScrollAnchor(.center, for: .alignment)
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .foregroundStyle(AeroTheme.text)
    .toolbarVisibility(.hidden, for: .navigationBar)
    .sensoryFeedback(.selection, trigger: days)
  }
}

private struct PracticeYear: View {
  let goal: PracticeGoal
  @Binding var frequency: Int
  let next: () -> Void
  @Environment(\.calendar) private var calendar
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var comparison: String {
    if goal.current.isEmpty { return "One dot for every day of the year." }
    if goal.difference == 0 { return "That’s your current pace. Slide to change it." }
    return "\(abs(goal.difference)) \(goal.difference > 0 ? "more" : "fewer") sessions than your current pace."
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        VStack(alignment: .leading, spacing: 0) {
          Text(goal.sessions, format: .number)
            .font(.system(size: 78, weight: .bold, design: .rounded)).monospacedDigit()
            .contentTransition(.numericText())
          Text("sessions a year").font(AeroTheme.display())
        }
        .accessibilityElement(children: .combine)
        Canvas { context, size in
          let stride = size.width / 25
          var index = 0
          for row in 0..<15 {
            let edge = min(row, 14 - row)
            let count = edge == 0 ? 22 : edge == 1 ? 23 : 25
            for column in 0..<count {
              let x = (CGFloat(column) + CGFloat(25 - count) / 2) * stride
              let rect = CGRect(x: x, y: CGFloat(row) * stride, width: stride, height: stride)
              let active = index < goal.sessions
              let inset = stride * (active ? 0.12 : 0.23)
              context.fill(Path(ellipseIn: rect.insetBy(dx: inset, dy: inset)),
                           with: .color(active ? AeroTheme.actionFill : AeroTheme.paper.opacity(0.3)))
              index += 1
            }
          }
        }
        .aspectRatio(25.0 / 15.0, contentMode: .fit)
        .padding(18)
        .background(AeroTheme.ink, in: .rect(cornerRadius: 24))
        .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 10) {
          Text(frequency == 1 ? "1 day a week" : "\(frequency) days a week")
            .font(.title2.bold()).monospacedDigit()
          Slider(value: Binding(get: { Double(frequency) }, set: { frequency = Int($0.rounded()) }),
                 in: 1...7, step: 1) {
            Text("Practice days per week")
          } minimumValueLabel: { Text("1") } maximumValueLabel: { Text("7") }
          .accessibilityValue("\(frequency) days per week")
          Text(comparison).font(.subheadline.weight(.medium))
          let days = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
          Text(days.filter { goal.weekdays.contains($0 + 1) }.map { calendar.shortStandaloneWeekdaySymbols[$0] }.joined(separator: " · ") + "  ×  52 weeks")
            .font(.footnote).foregroundStyle(AeroTheme.muted)
        }
        .aeroCard()
        Button("See my first session", action: next).buttonStyle(AeroButtonStyle())
      }
      .padding(AeroTheme.gutter)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
    }
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle("Your year")
    .navigationBarTitleDisplayMode(.inline)
    .animation(reduceMotion ? nil : .snappy, value: frequency)
    .sensoryFeedback(.selection, trigger: frequency)
  }
}

private struct OnboardingCreatePlayer: View {
  @Binding var profile: PlayerProfile
  @Binding var birthYear: String
  @Binding var acceptedTerms: Bool
  @Binding var readPrivacy: Bool
  let onFinish: (PlayerProfile, Bool) throws -> Void
  let onError: (String) -> Void

  @Environment(\.locale) private var locale
  @FocusState private var nameFocused: Bool
  @State private var document: AeroLegalDocument?

  var body: some View {
    Form {
      Section {
        VStack(alignment: .leading, spacing: 12) {
          Text("3 drills · About 15 min").font(.headline)
          Text("Bring a ball and mark a target on a wall.").font(.subheadline).foregroundStyle(AeroTheme.muted)
          ForEach(Array(PracticeGoal.starterDrills.enumerated()), id: \.element) { index, id in
            HStack(spacing: 12) {
              Text("\(index + 1)").font(.caption.bold())
                .frame(width: 26, height: 26)
                .background(AeroTheme.actionFill.opacity(0.18), in: Circle())
              Text(DashboardCatalog.byID[id]?.title ?? id.rawValue).font(.subheadline.weight(.medium))
            }
          }
        }
        .padding(.vertical, 6)
      }
      .listRowBackground(AeroTheme.surface)
      Section("Player Details") {
        TextField("Player name", text: $profile.name)
          .accessibilityLabel("Player name")
          .textContentType(.nickname)
          .textInputAutocapitalization(.words)
          .autocorrectionDisabled()
          .focused($nameFocused)
          .submitLabel(.done)
          .onSubmit { nameFocused = false }

        ProfileBirthFields(month: $profile.birthMonth, year: $birthYear)

        Picker("Position (optional)", selection: $profile.position) {
          Text("Not set").tag(PlayingPosition?.none)
          ForEach(PlayingPosition.allCases) { position in
            Text(position.title).tag(Optional(position))
          }
        }
      }
      .listRowBackground(AeroTheme.surface)

      OnboardingAcknowledgements(
        acceptedTerms: $acceptedTerms,
        readPrivacy: $readPrivacy,
        document: $document
      )

      Section {
        Button { finish(start: true) } label: {
          Text("Start training")
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(AeroTheme.ink)
            .frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .tint(AeroTheme.actionFill)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        Button("Explore Aero instead") { finish(start: false) }
          .frame(maxWidth: .infinity)
          .listRowBackground(Color.clear)
      }
    }
    .aeroSettingsForm()
    .tint(AeroTheme.accent)
    .controlSize(.large)
    .environment(\.defaultMinListRowHeight, 52)
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle("Your first session")
    .navigationBarTitleDisplayMode(.large)
    .toolbarVisibility(.visible, for: .navigationBar)
    .sheet(item: $document) { document in
      NavigationStack {
        AeroLegalView(document: document)
          .toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") { self.document = nil }
            }
          }
      }
    }
  }

  private func finish(start: Bool) {
    nameFocused = false
    do {
      var candidate = profile
      candidate.birthYear = parseBirthYear(birthYear, locale: locale)
      let player = try candidate.validated()
      guard acceptedTerms && readPrivacy else {
        onError(String(localized: "Agree to the Terms of Service and acknowledge the Privacy Policy."))
        return
      }
      try onFinish(player, start)
    } catch {
      onError(error.localizedDescription)
    }
  }
}

private struct OnboardingAcknowledgements: View {
  @Binding var acceptedTerms: Bool
  @Binding var readPrivacy: Bool
  @Binding var document: AeroLegalDocument?

  var body: some View {
    Section("Terms & Privacy") {
      Button("Read Terms of Service") { document = .terms }
      Toggle("I agree to the Terms of Service", isOn: $acceptedTerms)
      Button("Read Privacy Policy") { document = .privacy }
      Toggle("I have read the Privacy Policy", isOn: $readPrivacy)
    }
    .listRowBackground(AeroTheme.surface)
  }
}
