import SwiftUI

struct CombineView: View {
  let store: AeroStore
  let start: (TrainingRun) -> Void
  @State private var timingMethod: TimingMethod = .handTimed
  @AppStorage(TrainingRun.storageKey) private var savedRun: Data?
  @Environment(\.calendar) private var calendar

  private var profile: PlayerProfile? { store.profile }
  private var history: [CombineResult] {
    (profile?.combines ?? []).sorted { $0.date > $1.date }
  }

  var body: some View {
    Group {
      if profile != nil {
        ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
              Text("PLAYER ASSESSMENT")
                .font(.caption.bold()).tracking(1.4).foregroundStyle(AeroTheme.accent)
              Text("Training Combine")
                .font(AeroTheme.display(.largeTitle)).foregroundStyle(AeroTheme.text)
                .accessibilityAddTraits(.isHeader)
              Text("Test six skills in 11 drills. Each attempt counts toward your records. This report uses only today’s combine.")
                .font(.subheadline).foregroundStyle(AeroTheme.muted)
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 12) {
              if let latest = history.first {
                Text(checkInMessage(after: latest.date)).font(.subheadline.weight(.medium))
                NavigationLink {
                  List(history) { result in
                    NavigationLink {
                      CombineResultsView(result: result, previous: result.baseline(in: history))
                    } label: {
                      VStack(alignment: .leading, spacing: 5) {
                        Text(result.date.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                        Text("\(result.overallRole.rawValue) · \(result.overall) OVR · \(result.results.first?.timingMethod?.title ?? "")")
                          .font(.subheadline).foregroundStyle(AeroTheme.muted)
                      }
                    }
                  }
                  .navigationTitle("Combine history")
                } label: {
                  Label("View combine history", systemImage: "chart.xyaxis.line").frame(minHeight: 44)
                }
                Divider()
              }
              Label("Standardized protocol", systemImage: "checkmark.seal.fill")
                .font(.headline).foregroundStyle(AeroTheme.text)
              Text("Rest 120 seconds between timed trials and drills. Use the same timing method for both sprints.")
                .font(.subheadline).foregroundStyle(AeroTheme.muted)
              Picker("Sprint timing method", selection: $timingMethod) {
                ForEach(TimingMethod.allCases.filter { $0 != .video || AeroVisionView.isSupported }) { method in
                  Text(method.title).tag(method)
                }
              }
              .pickerStyle(.segmented)
              .disabled(savedRun != nil)
              .accessibilityHint("This timing method applies to both sprint drills.")
            }
            .aeroCard()

            VStack(alignment: .leading, spacing: 12) {
              Text("Assessment sequence")
                .font(.title2.weight(.semibold)).foregroundStyle(AeroTheme.text)
                .accessibilityAddTraits(.isHeader)
              ForEach(Array(DrillID.allCases.enumerated()), id: \.element) { index, id in
                if index > 0 { Divider() }
                if let drill = DashboardCatalog.byID[id] {
                  drillRow(index: index + 1, drill: drill)
                }
              }
            }
            .aeroCard()

            if history.isEmpty {
              Text("Repeat this assessment in 30 days to compare progress.")
                .font(.subheadline).foregroundStyle(AeroTheme.muted).aeroCard()
            }
          }
          .padding(.horizontal, AeroTheme.gutter)
          .padding(.bottom, 18)
          .frame(maxWidth: 640)
          .frame(maxWidth: .infinity)
        }
        .background(AeroTheme.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
          let active = savedRun.flatMap { try? JSONDecoder().decode(TrainingRun.self, from: $0) }
          Button(active == nil ? "Start Combine" : "Resume Combine", systemImage: "play.fill") {
            start(active ?? TrainingRun(combineID: UUID(), timingMethod: timingMethod))
          }
          .buttonStyle(AeroButtonStyle())
          .padding(.horizontal, AeroTheme.gutter)
          .padding(.top, 10)
          .padding(.bottom, 8)
          .background(AeroTheme.background)
        }
        .navigationTitle("Training Combine")
        .navigationBarTitleDisplayMode(.inline)
      } else {
        ContentUnavailableView("Player profile required", systemImage: "person.crop.circle.badge.exclamationmark",
                               description: Text("Create a player profile before starting an assessment."))
      }
    }
  }

  private func drillRow(index: Int, drill: DrillDefinition) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(alignment: .firstTextBaseline) {
        Text("\(index, format: .number.precision(.integerLength(2)))  \(drill.title)")
          .font(.subheadline.weight(.semibold)).foregroundStyle(AeroTheme.text)
        Spacer(minLength: 4)
        Text(attemptRule(for: drill.id))
          .font(.caption.weight(.medium)).foregroundStyle(AeroTheme.muted)
          .multilineTextAlignment(.trailing)
      }
      Text("\(drill.attribute.title) · \(drill.equipment)")
        .font(.caption).foregroundStyle(AeroTheme.muted)
      Text(drill.instructions)
        .font(.footnote).foregroundStyle(AeroTheme.text)
    }
    .accessibilityElement(children: .combine)
  }

  private func attemptRule(for id: DrillID) -> String {
    switch id {
    case .sprint10, .sprint20: "3 runs"
    case .coneSlalom, .weakFootSlalom: "2 runs"
    case .juggling: "1 maximum"
    case .firstTouch: "10 per side"
    case .longPass: "10 passes"
    case .mile: "1 mile"
    case .wallPassing, .weakFootWallPassing: "20 passes"
    case .targetShooting: "10 shots"
    }
  }

  private func checkInMessage(after date: Date) -> String {
    guard let next = calendar.date(byAdding: .day, value: 30, to: date) else {
      return "Repeat in 30 days to compare progress."
    }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: next)).day ?? 0
    return days > 0 ? "Repeat in about \(days) days for a 30-day comparison." : "Ready for a 30-day progress check-in."
  }
}

struct CombineResultsView: View {
  let result: CombineResult
  let previous: CombineResult?
  var done: (() -> Void)? = nil

  private var compatibleBaseline: CombineResult? {
    previous.flatMap { result.isCompatible(with: $0) ? $0 : nil }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 5) {
          Text("COMBINE COMPLETE").font(.caption.bold()).tracking(1.4).foregroundStyle(AeroTheme.accent)
          Text("Your assessment").font(AeroTheme.display(.largeTitle)).foregroundStyle(AeroTheme.text)
          Text(result.date.formatted(date: .long, time: .shortened))
            .font(.subheadline).foregroundStyle(AeroTheme.muted)
        }
        .padding(.top, 10)

        overallCard
        attributesCard
        positionsCard
        drillResultsCard
        if let next = Calendar.current.date(byAdding: .day, value: 30, to: result.date) {
          Text("30-day check-in: \(next.formatted(date: .abbreviated, time: .omitted)).")
            .font(.subheadline.weight(.medium)).foregroundStyle(AeroTheme.text).aeroCard()
        }
      }
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.bottom, 18)
      .frame(maxWidth: 640)
      .frame(maxWidth: .infinity)
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if let done {
        Button("Done", action: done)
          .buttonStyle(AeroButtonStyle())
          .padding(.horizontal, AeroTheme.gutter)
          .padding(.vertical, 10)
          .background(AeroTheme.background)
      }
    }
  }

  private var overallCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("OVERALL RATING").font(.caption.bold()).tracking(1).foregroundStyle(AeroTheme.muted)
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text("\(result.overall)").font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
          .foregroundStyle(AeroTheme.text)
        Text("/ 99 · \(result.overallRole.title)").font(.headline).foregroundStyle(AeroTheme.text)
        Spacer(minLength: 0)
        if let baseline = compatibleBaseline, let prior = baseline.positions[result.overallRole] {
          delta(result.overall - prior)
        }
      }
      Text("Rating model \(result.model.model) · \(result.referenceOnly ? "reference-only benchmarks" : "age-matched benchmarks")")
        .font(.footnote).foregroundStyle(AeroTheme.muted)
      if let baseline = compatibleBaseline {
        Text("Change since baseline · \(baseline.date.formatted(date: .abbreviated, time: .omitted))")
          .font(.subheadline.weight(.medium))
      } else if previous != nil {
        Label("Previous combine isn’t directly comparable. Rating model, drill protocol, timing method, or benchmark group changed.", systemImage: "info.circle")
          .font(.footnote).foregroundStyle(AeroTheme.muted)
      } else if previous == nil {
        Text("Complete another compatible combine to see progress.")
          .font(.footnote).foregroundStyle(AeroTheme.muted)
      }
    }
    .aeroCard()
  }

  private var attributesCard: some View {
    VStack(alignment: .leading, spacing: 11) {
      Text("SKILLS").font(.caption.bold()).tracking(1).foregroundStyle(AeroTheme.muted)
      ForEach(Attribute.allCases) { attribute in
        HStack(spacing: 8) {
          Text(attribute.title).font(.subheadline.weight(.medium)).foregroundStyle(AeroTheme.text)
          Spacer(minLength: 4)
          Text(result.attributes[attribute].map(String.init) ?? "—").monospacedDigit().fontWeight(.semibold)
          if let baseline = compatibleBaseline,
             let before = baseline.attributes[attribute], let after = result.attributes[attribute] {
            delta(after - before)
          }
        }
        .accessibilityElement(children: .combine)
      }
    }
    .aeroCard()
  }

  private var positionsCard: some View {
    VStack(alignment: .leading, spacing: 11) {
      Text("POSITION FITS").font(.caption.bold()).tracking(1).foregroundStyle(AeroTheme.muted)
      ForEach(PositionRole.allCases) { role in
        HStack(spacing: 8) {
          Text(role.title).font(.subheadline.weight(.medium)).foregroundStyle(AeroTheme.text)
          Spacer(minLength: 4)
          Text(result.positions[role].map(String.init) ?? "—").monospacedDigit().fontWeight(.semibold)
          if let baseline = compatibleBaseline,
             let before = baseline.positions[role], let after = result.positions[role] {
            delta(after - before)
          }
        }
        .accessibilityElement(children: .combine)
      }
    }
    .aeroCard()
  }

  private var drillResultsCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("RAW RESULTS").font(.caption.bold()).tracking(1).foregroundStyle(AeroTheme.muted)
      ForEach(Array(result.results.enumerated()), id: \.element.id) { index, session in
        if index > 0 { Divider() }
        if let drill = DashboardCatalog.byID[session.drillID] {
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text(drill.title).font(.subheadline.weight(.semibold)).foregroundStyle(AeroTheme.text)
              Spacer(minLength: 4)
              Text("\(drill.formattedResult(session.result)) \(drill.unit)")
                .font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(AeroTheme.text)
            }
            Text(rawTrials(session.input, drill: drill))
              .font(.caption).foregroundStyle(AeroTheme.muted)
            if let baseline = compatibleBaseline?.results.first(where: { $0.drillID == session.drillID }) {
              let change = session.result - baseline.result
              Text("Raw change: \(signed(change, drill: drill)) \(drill.unit)")
                .font(.caption.weight(.semibold)).foregroundStyle(AeroTheme.muted)
            }
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
    .aeroCard()
  }

  private func rawTrials(_ input: DrillInput, drill: DrillDefinition) -> String {
    switch input {
    case .sprint(let times, let method):
      return "\(method.title) · " + times.map { "\(drill.formattedResult($0)) s" }.joined(separator: " · ")
    case .juggling(let touches):
      return "Maximum touches: \(touches)"
    case .slalom(let trials):
      return trials.enumerated().map { index, trial in
        "Run \(index + 1): \(drill.formattedResult(trial.seconds)) s, \(trial.coneTouches) cone touches"
      }.joined(separator: " · ")
    case .firstTouch(let left, let right):
      return "Left: \(left) · Right: \(right)"
    case .longPass(let points):
      return "10 pass scores: " + points.map(String.init).joined(separator: ", ")
    case .mile(let minutes, let seconds):
      return "\(minutes):\(seconds.formatted(.number.precision(.integerAndFractionLength(integer: 2, fraction: 2)))) total time"
    case .hits(let count):
      return "Recorded hits: \(count)"
    }
  }

  private func delta(_ value: Int) -> some View {
    Text(value == 0 ? "—" : String(format: "%@%d", value > 0 ? "+" : "", value))
      .font(.caption.weight(.bold).monospacedDigit())
      .foregroundStyle(value > 0 ? AeroTheme.accent : AeroTheme.muted)
      .accessibilityLabel(value > 0 ? "up \(value)" : value < 0 ? "down \(abs(value))" : "no change")
  }

  private func signed(_ value: Double, drill: DrillDefinition) -> String {
    let magnitude = drill.formattedResult(abs(value))
    return value > 0 ? "+\(magnitude)" : value < 0 ? "−\(magnitude)" : "0"
  }
}
