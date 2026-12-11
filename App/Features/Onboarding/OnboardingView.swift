import SwiftUI
import UniformTypeIdentifiers

struct OnboardingView: View {
  let onFinish: (PlayerProfile) throws -> Void
  let onRestore: (Data) throws -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var transitionNamespace
  @State private var creatingPlayer = false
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
      OnboardingWelcome(
        restoring: restoring,
        transitionNamespace: transitionNamespace,
        onStart: { creatingPlayer = true },
        onRestore: { choosingBackup = true }
      )
      .navigationDestination(isPresented: $creatingPlayer) {
        let createPlayer = OnboardingCreatePlayer(
          profile: $profile,
          birthYear: $birthYear,
          acceptedTerms: $acceptedTerms,
          readPrivacy: $readPrivacy,
          onFinish: onFinish,
          onError: showError
        )
        if reduceMotion {
          createPlayer.navigationTransition(.automatic)
        } else {
          createPlayer.navigationTransition(.zoom(
            sourceID: OnboardingWelcomeActions.transitionID,
            in: transitionNamespace
          ))
        }
      }
    }
    .disabled(restoring)
    .sensoryFeedback(.impact(weight: .light), trigger: creatingPlayer) { _, presented in presented }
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

private struct OnboardingWelcome: View {
  let restoring: Bool
  let transitionNamespace: Namespace.ID
  let onStart: () -> Void
  let onRestore: () -> Void

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          OnboardingWordmark()

          VStack(spacing: -68) {
            AeroKickoffArtwork()
              .frame(maxWidth: .infinity)
              .frame(height: min(520, max(320, geometry.size.height * 0.65)))
              .overlay(alignment: .topTrailing) {
                AeroAppearancePicker(compact: true)
                  .padding(14)
              }

            OnboardingWelcomeActions(
              restoring: restoring,
              transitionNamespace: transitionNamespace,
              onStart: onStart,
              onRestore: onRestore
            )
            .padding(.horizontal, 18)
          }
        }
        .padding(.horizontal, AeroTheme.gutter)
        .padding(.vertical, 16)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
      }
      .defaultScrollAnchor(.center, for: .alignment)
    }
    .background {
      LinearGradient(colors: [AeroTheme.background, AeroTheme.elevated], startPoint: .center, endPoint: .bottomTrailing)
        .ignoresSafeArea()
    }
    .toolbarVisibility(.hidden, for: .navigationBar)
  }
}

private struct OnboardingWordmark: View {
  @ScaledMetric(relativeTo: .largeTitle) private var wordmarkSize: CGFloat = 104

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: "Aero")
        .font(.system(size: wordmarkSize, weight: .black).italic())
        .tracking(-0.055 * wordmarkSize)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(AeroTheme.text)
        .accessibilityAddTraits(.isHeader)
      Text("Soccer training")
        .font(.subheadline.weight(.semibold))
        .tracking(1.5)
        .textCase(.uppercase)
        .foregroundStyle(AeroTheme.muted)
    }
  }
}

private struct OnboardingWelcomeActions: View {
  static let transitionID = "createPlayer"

  let restoring: Bool
  let transitionNamespace: Namespace.ID
  let onStart: () -> Void
  let onRestore: () -> Void

  var body: some View {
    GlassEffectContainer(spacing: 8) {
      VStack(spacing: 10) {
        Button(action: onStart) {
          Label("Get Started", systemImage: "arrow.right")
            .foregroundStyle(AeroTheme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.glassProminent)
        .tint(AeroTheme.actionFill)
        .matchedTransitionSource(id: Self.transitionID, in: transitionNamespace)

        Button(action: onRestore) {
          HStack {
            if restoring {
              ProgressView().controlSize(.small).accessibilityHidden(true)
              Text("Restoring Backup…")
            } else {
              Label("Restore from Backup", systemImage: "arrow.down.document")
            }
          }
          .foregroundStyle(.primary)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Restore from Backup")
        .accessibilityValue(restoring ? Text("Restoring Backup…") : Text(verbatim: ""))
      }
      .font(.headline)
      .multilineTextAlignment(.center)
      .controlSize(.large)
      .buttonBorderShape(.capsule)
    }
  }
}

private struct OnboardingCreatePlayer: View {
  @Binding var profile: PlayerProfile
  @Binding var birthYear: String
  @Binding var acceptedTerms: Bool
  @Binding var readPrivacy: Bool
  let onFinish: (PlayerProfile) throws -> Void
  let onError: (String) -> Void

  @Environment(\.locale) private var locale
  @FocusState private var nameFocused: Bool
  @State private var document: AeroLegalDocument?

  var body: some View {
    Form {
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
        Button(action: finish) {
          Text("Start Training")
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
      }
    }
    .aeroSettingsForm()
    .tint(AeroTheme.accent)
    .controlSize(.large)
    .environment(\.defaultMinListRowHeight, 52)
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle("Create Player")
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

  private func finish() {
    nameFocused = false
    do {
      var candidate = profile
      candidate.birthYear = parseBirthYear(birthYear, locale: locale)
      let player = try candidate.validated()
      guard acceptedTerms && readPrivacy else {
        onError(String(localized: "Agree to the Terms of Service and acknowledge the Privacy Policy."))
        return
      }
      try onFinish(player)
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
