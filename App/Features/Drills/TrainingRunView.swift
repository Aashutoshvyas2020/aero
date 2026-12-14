import SwiftUI
import UIKit

struct TrainingRunView: View {
  let store: AeroStore
  let profile: PlayerProfile
  @State var run: TrainingRun
  @AppStorage(TrainingRun.storageKey) private var savedRun: Data?
  @State private var entry: TrainingRun.Step?
  @State private var videoEntry: TrainingRun.Step?
  @State private var confirmEnd = false
  @State private var timing = false
  @State private var combineResult: CombineResult?
  @State private var combineSaveError: String?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    let completed = run.completed(in: store.sessions)
    Group {
      if let index = run.next(after: completed) {
        field(index: index, completed: completed)
      } else if run.isCombine {
        if let combineResult {
          CombineResultsView(result: combineResult, previous: previousCombine, done: finish)
        } else {
          combineCompletion
        }
      } else {
        TrainingResultsView(profile: profile, sessions: store.sessions, completed: completed, done: finish)
      }
    }
    .interactiveDismissDisabled()
    .onChange(of: run, initial: true) { _, run in
      savedRun = try? JSONEncoder().encode(run)
    }
    .task(id: completed.count) {
      if run.isCombine && run.next(after: completed) == nil { saveCombine(completed) }
    }
    .fullScreenCover(item: $videoEntry) { step in
      if let index = run.steps.firstIndex(where: { $0.id == step.id }), let drill = DashboardCatalog.byID[step.drill] {
        AeroVisionView(drill: drill, store: store, id: step.id, combineID: run.combineID,
                       series: $run.steps[index].videoSeries, onSave: recorded)
      }
    }
    .sheet(item: $entry) { step in
      if let drill = DashboardCatalog.byID[step.drill] {
        DrillAttemptView(drill: drill, store: store, id: step.id, session: nil, locale: locale,
                         trialTimes: step.times, timingMethod: run.timingMethod, combineID: run.combineID, onSave: recorded)
      }
    }
    .confirmationDialog("End this session?", isPresented: $confirmEnd, titleVisibility: .visible) {
      Button("End Session", role: .destructive, action: finish)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Logged results stay in your history. Unrecorded times will be lost.")
    }
  }

  private func recorded(_ session: DrillSession) {
    if let index = run.steps.firstIndex(where: { $0.id == session.id }) { run.steps[index].times = [] }
    if run.completed(in: store.sessions).count < run.steps.count {
      run.rest = RecoveryClock(duration: run.isCombine ? 120 : 60, at: .now)
    }
  }

  private func finish() {
    savedRun = nil
    dismiss()
  }

  private var previousCombine: CombineResult? {
    guard let combineResult else { return nil }
    return combineResult.baseline(in: store.profile?.combines ?? [])
  }

  private var combineCompletion: some View {
    VStack(spacing: 16) {
      ProgressView().tint(AeroTheme.actionFill)
      Text(combineSaveError == nil ? "Saving your combine…" : "Combine complete")
        .font(.title2.bold())
        .foregroundStyle(AeroTheme.text)
      if let combineSaveError {
        Text("Your drill results are saved. The combine snapshot was not saved: \(combineSaveError)")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
          .multilineTextAlignment(.center)
        Button("Try Again") {
          saveCombine(run.completed(in: store.sessions))
        }
        .buttonStyle(AeroButtonStyle())
        Button("Save and Close") { dismiss() }.frame(minHeight: 44)
      }
    }
    .padding(AeroTheme.gutter)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(AeroTheme.background.ignoresSafeArea())
  }

  private func saveCombine(_ completed: [DrillSession]) {
    guard let combineID = run.combineID else { return }
    let catalog = DashboardCatalog.byID
    if let saved = store.profile?.combines?.first(where: { $0.id == combineID && $0.isValid(catalog: catalog) }) {
      combineResult = saved
      combineSaveError = nil
      return
    }
    do {
      let player = store.profile ?? profile
      let snapshot = try CombineResult(id: combineID, date: completed.map(\.performedAt).max() ?? .now, results: completed,
                                       expectedSessionIDs: run.steps.map(\.id), profile: player, catalog: catalog)
      var updated = player
      var combines = updated.combines ?? []
      combines.removeAll { $0.id == combineID }
      combines.append(snapshot)
      updated.combines = combines
      try store.saveProfile(updated)
      combineResult = snapshot
      combineSaveError = nil
    } catch {
      combineSaveError = error.localizedDescription
    }
  }

  private func field(index: Int, completed: [DrillSession]) -> some View {
    let step = run.steps[index]
    let drill = DashboardCatalog.byID[step.drill]!
    let goal = AeroRating(profile: profile, sessions: store.sessions, asOf: .now)
    let upcoming = run.steps.dropFirst(index + 1).first { next in !completed.contains { $0.id == next.id } }
    return VStack(spacing: 0) {
      HStack {
        Button("Save and Close", systemImage: "chevron.down") { dismiss() }
          .labelStyle(.iconOnly).frame(width: 44, height: 44).disabled(timing)
        Spacer()
        Text("DRILL \(completed.count + 1) OF \(run.steps.count)")
          .font(.caption.bold()).tracking(1.6)
        Spacer()
        Menu {
          Button("End Session", systemImage: "stop.fill", role: .destructive) { confirmEnd = true }
        } label: {
          Label("Session options", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 44, height: 44)
        }
      }
      .font(.headline)
      .tint(AeroTheme.paper)
      HStack(spacing: 6) {
        ForEach(run.steps) { item in
          let done = completed.contains { $0.id == item.id }
          Capsule().fill(done ? AeroTheme.actionFill : item.id == step.id ? AeroTheme.paper : AeroTheme.paper.opacity(0.18))
            .frame(height: 5)
        }
      }
      .padding(.top, 4).padding(.bottom, 16).accessibilityHidden(true)
      if let rest = run.rest {
        RecoveryView(clock: rest, next: drill.title, required: run.isCombine) {
          run.rest?.togglePause(at: .now)
        } advance: {
          run.rest = nil
        }
      } else if run.isCombine, let rest = step.recovery {
        RecoveryView(clock: rest, next: "Attempt \(run.steps[index].times.count + 1)", required: true) {
          run.steps[index].recovery?.togglePause(at: .now)
        } advance: {
          run.steps[index].recovery = nil
        }
      } else {
        FieldDrill(drill: drill, rating: goal, next: upcoming.flatMap { DashboardCatalog.byID[$0.drill]?.title },
                   step: $run.steps[index], timing: $timing, restBetweenTrials: run.isCombine,
                   timingMethod: run.timingMethod, record: { entry = run.steps[index] },
                   video: { videoEntry = run.steps[index] })
          .id(step.id)
      }
    }
    .frame(maxWidth: 560)
    .padding(.horizontal, AeroTheme.gutter)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .foregroundStyle(AeroTheme.paper)
    .background {
      LinearGradient(colors: [Color(red: 0.22, green: 0.17, blue: 0.15), AeroTheme.ink, Color(white: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
        .ignoresSafeArea()
    }
    .sensoryFeedback(.success, trigger: completed.count)
  }
}

private struct FieldDrill: View {
  let drill: DrillDefinition
  let rating: AeroRating
  let next: String?
  @Binding var step: TrainingRun.Step
  @Binding var timing: Bool
  let restBetweenTrials: Bool
  let timingMethod: TimingMethod?
  let record: () -> Void
  let video: () -> Void
  @State private var started: ContinuousClock.Instant?
  @State private var manualTime = ""
  @State private var previousIdleSetting = false
  @State private var confirmsDiscardVideoSeries = false
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.locale) private var locale

  var body: some View {
    let timed = step.trials > 0
    let sprint = drill.id == .sprint10 || drill.id == .sprint20
    let electronicSprint = timingMethod == .electronic && sprint
    let videoOnly = step.videoSeries != nil || (sprint && timingMethod == .video)
    let canRecord = AeroVisionView.isSupported && (!sprint || timingMethod == nil || timingMethod == .video)
      && started == nil && step.times.isEmpty
    let finishedTiming = step.times.count == step.trials
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        VStack(alignment: .leading, spacing: 6) {
          Text(drill.attribute.title.uppercased()).font(.caption.bold()).tracking(1.4).foregroundStyle(AeroTheme.actionFill)
          Text(drill.title).font(.system(.largeTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
        }
        if timed && !electronicSprint && !videoOnly { stopwatch }
        if electronicSprint && !finishedTiming { electronicAttempt }
        bests
        if !timed || videoOnly { DrillSetupDiagram(drill: drill.id) }
        LabeledContent("Equipment", value: drill.equipment)
          .font(.subheadline)
        Text(drill.instructions).font(.body).lineSpacing(3)
        if let next {
          Label("Up next · \(next)", systemImage: "forward.end.fill")
            .font(.subheadline.weight(.medium)).foregroundStyle(AeroTheme.paper.opacity(0.72))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.bottom, 12)
    }
    .scrollIndicators(.hidden)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: 5) {
        if canRecord {
          Button(step.videoSeries == nil ? "Use camera" : "Continue video runs", systemImage: "camera.fill", action: video)
            .buttonStyle(AeroButtonStyle())
        }
        if step.videoSeries != nil {
          Button("Discard camera runs", role: .destructive) { confirmsDiscardVideoSeries = true }
            .font(.subheadline).frame(minHeight: 44)
        }
        if !videoOnly && !finishedTiming {
          if electronicSprint {
            Button(step.times.isEmpty ? "Save Electronic Attempt" : "Save Attempt \(step.times.count + 1)") {
              recordElectronicTime()
            }
            .buttonStyle(AeroButtonStyle())
            .disabled(manualSeconds == nil)
          } else {
            if canRecord {
              HStack(spacing: 20) {
                Button("Use timer", action: toggleTiming)
                if !restBetweenTrials { Button("Log manually", action: record) }
              }.font(.headline).frame(minHeight: 44).tint(AeroTheme.paper)
            } else {
              Button(action: toggleTiming) {
                Label(started == nil ? "Start Timer" : "Stop Timer", systemImage: started == nil ? "play.fill" : "stop.fill")
                  .padding(.vertical, 5)
              }
              .buttonStyle(AeroButtonStyle())
              if started == nil && !restBetweenTrials {
                Button(step.times.isEmpty ? "Enter Result Manually" : "Enter Remaining Results", action: record)
                  .font(.headline).frame(minHeight: 44).tint(AeroTheme.paper)
              }
            }
          }
        } else if !videoOnly {
          if canRecord {
            Button("Log manually", action: record).font(.headline).frame(minHeight: 44).tint(AeroTheme.paper)
          } else {
            Button("Record Attempt", systemImage: "checkmark", action: record).buttonStyle(AeroButtonStyle())
          }
        }
      }
      .padding(.vertical, 10)
      .background(Color(white: 0.09).ignoresSafeArea(edges: .bottom))
    }
    .sensoryFeedback(.impact, trigger: started != nil)
    .confirmationDialog("Discard unfinished camera runs?", isPresented: $confirmsDiscardVideoSeries, titleVisibility: .visible) {
      Button("Discard camera runs", role: .destructive) {
        if restBetweenTrials { step.recovery = step.videoSeries?.recovery }
        step.videoSeries = nil
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("You’ll lose the runs you confirmed for this unfinished drill. Saved results stay in your history.")
    }
    .onChange(of: started != nil) { _, active in timing = active }
    .onAppear {
      previousIdleSetting = UIApplication.shared.isIdleTimerDisabled
      UIApplication.shared.isIdleTimerDisabled = true
    }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = previousIdleSetting }
  }


  private var electronicAttempt: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Attempt \(step.times.count + 1) of \(step.trials)")
        .font(.headline.monospacedDigit())
      Text("Enter one electronic result. Rest 120 seconds between attempts.")
        .font(.subheadline).foregroundStyle(AeroTheme.paper.opacity(0.75))
      HStack(spacing: 10) {
        TextField("0.00", text: $manualTime)
          .keyboardType(.decimalPad)
          .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
          .multilineTextAlignment(.center)
          .accessibilityLabel("Electronic sprint time")
        Text("seconds").font(.subheadline.weight(.medium))
      }
      .padding(12)
      .background(.white.opacity(0.06), in: .rect(cornerRadius: 18))
      if !step.times.isEmpty {
        Text(step.times.map { drill.formattedResult($0) + " s" }.joined(separator: "  ·  "))
          .font(.headline.monospacedDigit())
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(.vertical, 18)
    .padding(.horizontal, 12)
    .background(.white.opacity(0.06), in: .rect(cornerRadius: 24))
  }

  private var manualSeconds: Double? {
    let formatter = NumberFormatter()
    formatter.locale = locale
    formatter.numberStyle = .decimal
    guard let value = formatter.number(from: manualTime)?.doubleValue, value.isFinite, value >= 0.01 else { return nil }
    return (value * 100).rounded() / 100
  }

  private func recordElectronicTime() {
    guard let seconds = manualSeconds else { return }
    step.times.append(seconds)
    manualTime = ""
    if step.times.count < step.trials {
      step.recovery = RecoveryClock(duration: 120, at: .now)
    }
  }
  private var bests: some View {
    let best = rating.records[drill.id]?.best
    let normalized = AeroRating.scoringInputs(rating.records)[drill.id].flatMap { try? RatingEngine.normalize($0, drill: drill.id) }
    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
    return layout {
      metric("Personal best", best.map { "\(drill.formattedResult($0)) \(drill.unit)" } ?? "—")
      metric("Drill rating", normalized.map { RatingValue(raw: $0).displayed.formatted() } ?? "—")
    }
  }

  private func metric(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.footnote.weight(.medium)).foregroundStyle(AeroTheme.paper.opacity(0.72))
      Text(value).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private var stopwatch: some View {
    VStack(spacing: 10) {
      Text("Attempt \(min(step.trials, step.times.count + 1)) of \(step.trials)")
        .font(.headline.monospacedDigit())
      if let started {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
          clock(started.duration(to: .now))
        }
      } else {
        clock(.seconds(step.times.last ?? 0))
      }
      if !step.times.isEmpty {
        Text(step.times.map { drill.formattedResult($0) + " s" }.joined(separator: "  ·  "))
          .font(.headline.monospacedDigit())
        if started == nil && !restBetweenTrials {
          Button("Redo Last Attempt", systemImage: "arrow.counterclockwise") { step.times.removeLast() }
            .font(.subheadline.weight(.semibold)).tint(AeroTheme.paper).frame(minHeight: 44)
        }
      }
      if drill.attribute == .speed {
        Text(!restBetweenTrials && rating.timingMethod == .electronic
             ? "Your sprint bests use electronic timing. Enter electronic results manually to compare."
             : "Have a partner time each sprint by hand.")
          .font(.footnote).foregroundStyle(AeroTheme.paper.opacity(0.75))
      }
    }
    .multilineTextAlignment(.center)
    .padding(.vertical, 18)
    .padding(.horizontal, 12)
    .frame(maxWidth: .infinity)
    .background(.white.opacity(0.06), in: .rect(cornerRadius: 24))
  }

  private func clock(_ duration: Duration) -> some View {
    Text(duration, format: .time(pattern: .minuteSecond(padMinuteToLength: 1, fractionalSecondsLength: 2)))
      .font(.system(size: 76, weight: .bold, design: .rounded).monospacedDigit())
      .lineLimit(1).minimumScaleFactor(0.45)
      .accessibilityAddTraits(.updatesFrequently)
  }

  private func toggleTiming() {
    if let start = started {
      let elapsed = start.duration(to: .now).components
      let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
      started = nil
      timing = false
      if seconds >= 0.01 {
        step.times.append((seconds * 100).rounded() / 100)
        if restBetweenTrials && step.times.count < step.trials {
          step.recovery = RecoveryClock(duration: 120, at: .now)
        }
      }
    } else {
      started = .now
    }
  }
}

struct RecoveryView: View {
  let clock: RecoveryClock
  let next: String
  let required: Bool
  let togglePause: () -> Void
  let advance: () -> Void

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let remaining = clock.remaining(at: context.date)
      let ready = remaining == 0
      ScrollView {
        VStack(spacing: 24) {
          Text(ready ? "Ready to continue" : "Recovery")
            .font(.title.bold()).accessibilityAddTraits(.isHeader)
          AeroRing(progress: remaining / clock.duration, tint: AeroTheme.actionFill, lineWidth: 14)
            .frame(maxWidth: 260)
            .overlay {
              Text(Duration.seconds(remaining.rounded(.up)), format: .time(pattern: .minuteSecond))
                .font(.system(size: 60, weight: .bold, design: .rounded).monospacedDigit())
                .accessibilityAddTraits(.updatesFrequently)
            }
          VStack(spacing: 6) {
            Text("UP NEXT").font(.caption.bold()).tracking(1.2).foregroundStyle(AeroTheme.actionFill)
            Text(next).font(.title2.bold())
          }
        }
        .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.vertical, 18)
      }
      .defaultScrollAnchor(.center, for: .alignment)
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 8) {
          if !ready {
            Button(clock.isPaused ? "Resume" : "Pause", systemImage: clock.isPaused ? "play.fill" : "pause.fill", action: togglePause)
              .font(.headline).tint(AeroTheme.paper).frame(minHeight: 44)
          }
          if ready || !required {
            Button(ready ? "Continue" : "Skip Rest", systemImage: "forward.end.fill", action: advance)
              .buttonStyle(AeroButtonStyle())
          }
        }
        .padding(.vertical, 12)
      }
      .sensoryFeedback(.success, trigger: ready) { _, ready in ready }
    }
  }
}
