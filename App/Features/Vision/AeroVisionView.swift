import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct AeroVisionView: View {
  static var isSupported: Bool {
    #if targetEnvironment(simulator)
    return true // Video import works without a physical camera.
    #else
    var info = utsname()
    guard uname(&info) == 0 else { return false }
    let identifier = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    // iPhone17,x is the hardware identifier for the iPhone 16 family, including 16e.
    guard identifier.hasPrefix("iPhone"), let generation = Int(identifier.dropFirst(6).prefix { $0.isNumber }) else { return false }
    return generation >= 17
    #endif
  }

  let drill: DrillDefinition
  let store: AeroStore
  let id: UUID
  let combineID: UUID?
  let onSave: (DrillSession) -> Void
  private let savedSeries: Binding<VisionSeries?>?
  private enum Stage: Equatable {
    case welcome, preparing, importing(URL), align, counting, recording, analyzing, review, rest
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @State private var stage: Stage
  @State private var series: VisionSeries
  @State private var setup: VisionSetup
  @State private var camera = VisionCamera()
  @State private var player = AVPlayer()
  @State private var speech = AVSpeechSynthesizer()
  @State private var clip: VisionClip?
  @State private var result = VisionEstimate()
  @State private var progress = 0.0
  @State private var countdown = 0
  @State private var importing = false
  @State private var previewTime = 0.0
  @State private var problem: String?
  @State private var confirmExit = false
  @State private var wasIdleDisabled = false

  init(drill: DrillDefinition, store: AeroStore, id: UUID, combineID: UUID?, series: Binding<VisionSeries?>? = nil,
       onSave: @escaping (DrillSession) -> Void) {
    self.drill = drill
    self.store = store
    self.id = id
    self.combineID = combineID
    self.onSave = onSave
    savedSeries = series
    let partial = series?.wrappedValue ?? VisionSeries()
    _series = State(initialValue: partial)
    _stage = State(initialValue: partial.recovery == nil ? .welcome : .rest)
    _setup = State(initialValue: VisionSetup(for: drill.id))
  }

  private var attempt: String {
    setup.trials == 1 ? drill.title : "Run \(series.times.count + 1) of \(setup.trials)"
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Button("Close", systemImage: "chevron.down") {
          if stage == .review || stage == .recording || (savedSeries == nil && !series.times.isEmpty) {
            confirmExit = true
          } else { leave() }
        }
        .labelStyle(.iconOnly).frame(width: 44, height: 44)
        Spacer()
        Text("AERO VISION").font(.caption.bold()).tracking(1.5).accessibilityAddTraits(.isHeader)
        Spacer()
        Color.clear.frame(width: 44, height: 44)
      }
      .padding(.horizontal, 12)
      .foregroundStyle(AeroTheme.text)
      .tint(AeroTheme.text)
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .foregroundStyle(AeroTheme.text)
    .preferredColorScheme(stage == .welcome || stage == .review ? nil : .dark)
    .interactiveDismissDisabled()
    .task(id: stage) { [stage] in
      guard !Task.isCancelled else { return }
      await perform(stage)
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.movie]) { selection in
      do { stage = .importing(try selection.get()) }
      catch { problem = error.localizedDescription }
    }
    .alert("Aero Vision", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
      Button("OK") { problem = nil }
      if AVCaptureDevice.authorizationStatus(for: .video) == .denied,
         let settings = URL(string: UIApplication.openSettingsURLString) {
        Link("Open Settings", destination: settings)
      }
    } message: { Text(problem ?? "") }
    .confirmationDialog("Leave this attempt?", isPresented: $confirmExit, titleVisibility: .visible) {
      Button("Leave attempt", role: .destructive) { leave() }
      Button("Keep going", role: .cancel) {}
    } message: {
      Text(savedSeries == nil ? "This clip and any unfinished runs won’t be saved." : "Only runs you already confirmed will stay in the session.")
    }
    .onAppear {
      wasIdleDisabled = UIApplication.shared.isIdleTimerDisabled
      UIApplication.shared.isIdleTimerDisabled = true
    }
    .onDisappear {
      // Full-screen replay can cover this view without dismissing the attempt.
      if stage != .review { resetClip() }
      UIApplication.shared.isIdleTimerDisabled = wasIdleDisabled
    }
    .onChange(of: camera.aspectRatio) { _, aspect in
      if clip == nil { setup.aspectRatio = aspect }
    }
    .onChange(of: scenePhase) { _, newValue in
      guard newValue == .background else { return }
      player.pause()
      if stage == .preparing || stage == .recording || stage == .counting || (stage == .align && clip == nil) {
        resetClip()
        stage = .welcome
        problem = "Recording stopped. Set up again when you’re ready."
      }
    }
  }

  @ViewBuilder private var content: some View {
    switch stage {
    case .welcome:
      welcome
    case .preparing, .importing, .analyzing:
      VStack(spacing: 18) {
        if stage == .analyzing {
          Text(setup.timed ? "Finding your time…" : "Tracking the ball…").font(.title2.bold())
          ProgressView(value: progress).frame(maxWidth: 260).accessibilityLabel("Video analysis")
        } else {
          ProgressView(stage == .preparing ? "Opening camera…" : "Opening video…")
        }
        Button("Cancel") { resetClip(); stage = .welcome }.frame(minHeight: 44)
      }.padding()
    case .align, .counting, .recording:
      alignment
    case .review:
      if let clip {
        VisionReview(setup: setup, clip: clip, player: player, estimate: result,
                     lastTrial: series.times.count + 1 == setup.trials, confirm: accept, retry: {
          resetClip()
          stage = .welcome
        })
      }
    case .rest:
      if let recovery = series.recovery {
        RecoveryView(clock: recovery, next: attempt, required: true) {
          series.recovery?.togglePause(at: .now)
          savedSeries?.wrappedValue = series
        } advance: {
          series.recovery = nil
          savedSeries?.wrappedValue = series
          stage = .welcome
        }
        .foregroundStyle(AeroTheme.paper).padding(.horizontal, AeroTheme.gutter)
      }
    }
  }

  private var welcome: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        VStack(alignment: .leading, spacing: 8) {
          Text(attempt).font(.subheadline.bold()).foregroundStyle(AeroTheme.accent)
          Text(setup.headline).font(AeroTheme.display(.largeTitle)).fixedSize(horizontal: false, vertical: true)
          Text(setup.instruction).font(.body).foregroundStyle(AeroTheme.muted)
        }
        DrillSetupDiagram(drill: drill.id)
        Label(setup.placement, systemImage: "play.rectangle").font(.headline).labelStyle(.titleAndIcon)
          .fixedSize(horizontal: false, vertical: true)
        if setup.needsFoot {
          VStack(alignment: .leading, spacing: 10) {
            Text(drill.id == .wallPassing ? "Your strong foot?" : "Your weak foot?").font(.headline)
            HStack {
              ForEach([true, false], id: \.self) { left in
                let selected = setup.leftFoot == left
                Button {
                  setup.leftFoot = left
                } label: {
                  HStack {
                    if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
                    Text(left ? "Left" : "Right")
                  }
                  .frame(maxWidth: .infinity, minHeight: 46)
                  .font(.headline)
                  .foregroundStyle(selected ? AeroTheme.ink : AeroTheme.text)
                  .background(selected ? AeroTheme.actionFill : AeroTheme.elevated, in: .rect(cornerRadius: 12))
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
              }
            }
          }.aeroCard()
        }
        if drill.id == .mile {
          Stepper("Finish on return \(setup.laps)", value: $setup.laps, in: 1...4).font(.headline).aeroCard()
        }
        if let last = series.times.last {
          Text("Last run: \(drill.formattedResult(last)) s").font(.headline.monospacedDigit())
        }
      }
      .padding(AeroTheme.gutter).frame(maxWidth: 600, alignment: .leading).frame(maxWidth: .infinity)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: 5) {
        Text("Only on this iPhone. Nothing saves until you confirm.")
          .font(.footnote).foregroundStyle(AeroTheme.muted).multilineTextAlignment(.center).padding(.bottom, 6)
        Button("Open camera") { stage = .preparing }.buttonStyle(AeroButtonStyle())
        Button("Use a video from Files") { importing = true }.font(.headline).frame(minHeight: 44)
      }
      .disabled(setup.needsFoot && setup.leftFoot == nil)
      .frame(maxWidth: 560).padding(.horizontal, AeroTheme.gutter).padding(.top, 12)
      .background(AeroTheme.background)
    }
  }

  private var alignment: some View {
    GeometryReader { geometry in
      let wide = geometry.size.width > geometry.size.height * 1.35
      let layout = wide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 14))
      layout {
        Color.black
          .aspectRatio(clip?.aspect ?? camera.aspectRatio, contentMode: .fit)
          .overlay {
            if clip != nil { FrozenPreview(player: player) }
            else { VisionCameraPreview(camera: camera) }
          }
          .overlay { VisionGuides(setup: $setup, editing: stage == .align) }
          .clipShape(.rect(cornerRadius: 16))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        ViewThatFits(in: .vertical) {
          cameraControls
          ScrollView { cameraControls }
        }.frame(width: wide ? max(210, geometry.size.width * 0.32) : nil)
      }
    }
    .padding(.horizontal, 14).padding(.bottom, 12)
  }

  private var cameraControls: some View {
    VStack(spacing: 12) {
      switch stage {
      case .align:
        Text(setup.alignment).font(.headline).multilineTextAlignment(.center)
        if let clip {
          Slider(value: $previewTime, in: 0...clip.duration)
            .accessibilityLabel("Find a setup frame")
            .onChange(of: previewTime) { _, seconds in
              let time = min(seconds, max(0, clip.duration - clip.frameInterval))
              player.seek(to: CMTime(seconds: clip.offset + time, preferredTimescale: 60_000),
                          toleranceBefore: .zero, toleranceAfter: .zero)
            }
        } else {
          Text("Hold still until you hear “Go”.").font(.subheadline).multilineTextAlignment(.center)
        }
        if !setup.validMarkers {
          Text(setup.drill == .firstTouch ? "Put Left to the left of Right." : "Move the markers farther apart.")
            .font(.subheadline).multilineTextAlignment(.center)
        }
        Button(clip == nil ? "Start countdown" : "Check video") {
          stage = clip == nil ? .counting : .analyzing
        }
        .disabled(!setup.validMarkers).buttonStyle(AeroButtonStyle())
      case .counting:
        Text("\(countdown)").font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
        Text("Get in position").font(.headline)
        Button("Cancel") { speech.stopSpeaking(at: .immediate); stage = .align }.frame(minHeight: 44)
      case .recording:
        if camera.elapsed < VisionCamera.cueDelay {
          Text("Hold still").font(.title.bold())
        } else if camera.elapsed < VisionCamera.cueDelay + 2 {
          Text("Go!").font(.largeTitle.bold())
        } else {
          Text(Duration.seconds(camera.elapsed).formatted(.time(pattern: .minuteSecond)))
            .font(.largeTitle.monospacedDigit().bold()).accessibilityLabel("Recording time")
        }
        Button("Stop", systemImage: "stop.fill") { camera.stop() }.buttonStyle(AeroButtonStyle())
      default: EmptyView()
      }
    }.fixedSize(horizontal: false, vertical: true)
  }

  private func perform(_ operation: Stage) async {
    var pending: URL?
    defer { if let pending { try? FileManager.default.removeItem(at: pending) } }
    do {
      switch operation {
      case .preparing:
        try await camera.prepare(for: setup)
        try Task.checkCancellation()
        setup.aspectRatio = camera.aspectRatio
        stage = .align
      case .counting:
        for second in (1...8).reversed() {
          countdown = second
          if second <= 3 { speak(String(second)) }
          try await Task.sleep(for: .seconds(1))
        }
        stage = .recording
      case .recording, .importing:
        let url: URL
        if case .importing(let source) = operation {
          url = try await VisionClip.copyVideo(source)
          pending = url
        } else {
          url = try VisionClip.destination()
          pending = url
          try await camera.record(to: url, setup: setup) { speak("Go") }
          camera.close()
          try Task.checkCancellation()
          speak("Done")
        }
        try Task.checkCancellation()
        let loaded = try await VisionClip(url: url)
        try Task.checkCancellation()
        clip = loaded
        setup.aspectRatio = loaded.aspect
        previewTime = 0
        pending = nil
        player.isMuted = true
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        if loaded.offset > 0 {
          await player.seek(to: CMTime(seconds: loaded.offset, preferredTimescale: 60_000))
          try Task.checkCancellation()
        }
        stage = operation == .recording ? .analyzing : .align
      case .analyzing:
        guard let clip else { return }
        progress = 0
        let measured = try await VisionMovie.analyze(url: clip.url, setup: setup) { value in progress = value }
        try Task.checkCancellation()
        result = measured
        stage = .review
      default: break
      }
    } catch {
      guard !Task.isCancelled, stage == operation else { return }
      if stage == .analyzing, clip != nil {
        result = VisionEstimate(warning: "Couldn’t measure this clip. Check the replay and enter the result.")
        stage = .review
      } else {
        resetClip()
        stage = .welcome
        problem = error.localizedDescription
      }
    }
  }

  private func speak(_ text: String) {
    let cue = AVSpeechUtterance(string: text)
    cue.voice = AVSpeechSynthesisVoice(language: "en-US")
    speech.speak(cue)
  }

  private func leave() {
    resetClip()
    dismiss()
  }

  private func resetClip() {
    camera.close()
    speech.stopSpeaking(at: .immediate)
    player.pause()
    player.replaceCurrentItem(with: nil)
    if let clip { try? FileManager.default.removeItem(at: clip.url) }
    clip = nil
  }

  private func accept(_ measurement: VisionEstimate) {
    var updated = series
    if setup.timed {
      guard let start = measurement.start, let finish = measurement.finish, finish > start else { return }
      updated.times.append(((finish - start) * 100).rounded() / 100)
      if setup.isSlalom, let count = measurement.count { updated.penalties.append(count) }
    }
    if setup.trials > 1 && updated.times.count < setup.trials {
      if combineID != nil { updated.recovery = RecoveryClock(duration: 120, at: .now) }
      series = updated
      savedSeries?.wrappedValue = updated
      resetClip()
      stage = combineID == nil ? .welcome : .rest
      return
    }
    do {
      let input = try measurement.input(for: drill.id, series: updated)
      let session = try DrillSession(id: id, drill: drill, performedAt: .now, input: input,
                                     combineID: combineID, visionVersion: 1)
      try store.saveSession(session)
      savedSeries?.wrappedValue = nil
      onSave(session)
      leave()
    } catch {
      problem = error.localizedDescription
    }
  }
}
