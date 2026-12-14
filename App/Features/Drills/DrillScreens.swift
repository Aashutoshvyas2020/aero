import Accessibility
import Charts
import SwiftUI

struct DrillsView: View {
  let store: AeroStore
  let transition: Namespace.ID
  @State private var selection: Attribute?
  @State private var searchText = ""

  private var visibleDrills: [DrillDefinition] {
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    return DrillDefinition.catalog.filter { drill in
      (selection == nil || selection == drill.attribute)
        && (query.isEmpty
          || drill.title.localizedStandardContains(query)
          || drill.attribute.title.localizedStandardContains(query)
          || drill.equipment.localizedStandardContains(query)
          || drill.instructions.localizedStandardContains(query))
    }
  }

  var body: some View {
    let sessionsByDrill = Dictionary(grouping: store.sessions, by: \.drillID)
    let drills = visibleDrills
    List {
      AeroFilter(selection: $selection)
        .listRowBackground(AeroTheme.background)
        .listRowSeparator(.hidden)

      Section {
        if drills.isEmpty {
          ContentUnavailableView {
            Label(searchText.isEmpty ? "No drills in this attribute" : "No matching drills", systemImage: "magnifyingglass")
          } description: {
            Text(searchText.isEmpty ? "Choose another attribute." : "Try a different name or attribute.")
          }
          .listRowBackground(AeroTheme.background)
        } else {
          ForEach(drills) { drill in
            NavigationLink(value: drill.id) {
              DrillRow(drill: drill, sessions: sessionsByDrill[drill.id] ?? [])
            }
            .matchedTransitionSource(id: drill.id, in: transition)
            .listRowBackground(AeroTheme.background)
          }
        }
      } header: {
        Text("\(drills.count) drills")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
          .textCase(nil)
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle("Drills")
    .navigationBarTitleDisplayMode(.large)
    .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search drills")
  }
}

struct DrillDetailView: View {
  let drill: DrillDefinition
  let store: AeroStore

  @State private var attemptSheet: AttemptSheet?
  @State private var visionAttempt: AttemptSheet?
  @State private var pendingDeletion: DrillSession?
  @State private var confirmsDeletion = false
  @State private var deleteError: String?
  @State private var savedAttempt: DrillSession?
  @Namespace private var logTransition
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.locale) private var locale

  var body: some View {
    let sessions = store.sessions.filter { $0.drillID == drill.id }
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 18) {
        DrillSetupDiagram(drill: drill.id)
        DrillInstructions(equipment: drill.equipment, instructions: drill.instructions)
        DrillSummary(drill: drill, sessions: sessions)
        DrillPerformanceChart(drill: drill, sessions: sessions)
        DrillHistory(
          drill: drill,
          sessions: sessions,
          deleteError: deleteError,
          onEdit: {
            savedAttempt = nil
            attemptSheet = AttemptSheet(session: $0)
          },
          onDelete: {
            pendingDeletion = $0
            confirmsDeletion = true
          }
        )
        let configuration = RatingConfiguration.observed
        if configuration.protocolVersion == drill.protocolVersion,
           let benchmark = configuration.drills[drill.id] {
          Divider()
          DrillBenchmarkView(drill: drill, benchmark: benchmark, ages: configuration.benchmarkAges)
        }
      }
      .padding(AeroTheme.gutter)
    }
    .safeAreaBar(edge: .bottom, spacing: 0) {
      VStack(spacing: 8) {
        if let savedAttempt {
          Label {
            Text("Saved · \(drill.formattedResult(savedAttempt.result)) \(drill.unit)")
              .font(.footnote.weight(.semibold))
          } icon: {
            Image(systemName: "checkmark.circle.fill")
              .foregroundStyle(AeroTheme.accent)
              .accessibilityHidden(true)
          }
          .multilineTextAlignment(.center)
          .lineLimit(2)
        }
        if AeroVisionView.isSupported {
          Button {
            savedAttempt = nil
            visionAttempt = AttemptSheet()
          } label: {
            Label("Use camera", systemImage: "camera.fill")
              .font(.headline)
              .foregroundStyle(AeroTheme.ink)
              .frame(maxWidth: .infinity, minHeight: 50)
          }
          .buttonStyle(.glassProminent)
          .buttonBorderShape(.capsule)
          .tint(AeroTheme.actionFill)

          Button("Log manually", systemImage: "square.and.pencil") {
            savedAttempt = nil
            attemptSheet = AttemptSheet()
          }
          .font(.subheadline.weight(.semibold))
          .frame(minHeight: 44)
          .matchedTransitionSource(id: "logAttempt", in: logTransition)
        } else {
          Button {
            savedAttempt = nil
            attemptSheet = AttemptSheet()
          } label: {
            Label("Log Attempt", systemImage: "plus")
              .font(.headline)
              .foregroundStyle(AeroTheme.ink)
              .frame(maxWidth: .infinity, minHeight: 50)
          }
          .buttonStyle(.glassProminent)
          .buttonBorderShape(.capsule)
          .tint(AeroTheme.actionFill)
          .matchedTransitionSource(id: "logAttempt", in: logTransition)
        }
      }
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.vertical, 10)
    }
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle(drill.title)
    .navigationBarTitleDisplayMode(.inline)
    .sensoryFeedback(.success, trigger: savedAttempt) { _, newValue in newValue != nil }
    .fullScreenCover(item: $visionAttempt, onDismiss: announceSavedAttempt) { request in
      AeroVisionView(drill: drill, store: store, id: request.id, combineID: nil) {
        savedAttempt = $0
      }
    }
    .sheet(item: $attemptSheet, onDismiss: announceSavedAttempt) { sheet in
      let editor = DrillAttemptView(drill: drill, store: store, id: sheet.id, session: sheet.session, locale: locale) {
        savedAttempt = $0
      }
      if reduceMotion || sheet.session != nil {
        editor
      } else {
        editor.navigationTransition(.zoom(sourceID: "logAttempt", in: logTransition))
      }
    }
    .alert("Delete Attempt?", isPresented: $confirmsDeletion, presenting: pendingDeletion) { session in
      Button("Delete Attempt", role: .destructive) {
        pendingDeletion = nil
        do {
          try store.deleteSession(id: session.id)
          if savedAttempt?.id == session.id { savedAttempt = nil }
          deleteError = nil
        } catch {
          deleteError = error.localizedDescription
        }
      }
      Button("Cancel", role: .cancel) { pendingDeletion = nil }
    } message: { session in
      Text("The attempt from \(session.performedAt, format: .dateTime.month(.abbreviated).day().year()) will be permanently deleted.")
    }
  }

  private func announceSavedAttempt() {
    guard let savedAttempt else { return }
    let result = drill.formattedResult(savedAttempt.result)
    let unit = drill.unit == "s" ? String(localized: "seconds") : drill.unit
    AccessibilityNotification.Announcement(String(localized: "Attempt saved. Result: \(result) \(unit).")).post()
  }

  private struct AttemptSheet: Identifiable {
    let id: UUID
    let session: DrillSession?

    init(session: DrillSession? = nil) {
      id = session?.id ?? UUID()
      self.session = session
    }
  }
}

private struct DrillRow: View {
  let drill: DrillDefinition
  let sessions: [DrillSession]

  var body: some View {
    HStack(spacing: 12) {
      CourseMap(drill: drill.id, progress: 1)
        .frame(width: 58, height: 48)
        .padding(8)
        .background(AeroTheme.ink, in: .rect(cornerRadius: 14))
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 6) {
        Text(drill.title)
          .font(.headline)
          .foregroundStyle(AeroTheme.text)
        HStack(spacing: 6) {
          Text(drill.attribute.code)
            .font(.caption2.weight(.bold))
            .foregroundStyle(drill.attribute.tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(drill.attribute.tint.opacity(0.14), in: Capsule())
          Text(drill.attribute.title)
            .font(.caption)
            .foregroundStyle(AeroTheme.muted)
        }
      }
      Spacer(minLength: 4)
      DrillCompactRecords(drill: drill, sessions: sessions)
    }
    .padding(.vertical, 6)
    .accessibilityElement(children: .combine)
  }
}

private struct DrillCompactRecords: View {
  let drill: DrillDefinition
  let sessions: [DrillSession]

  private var isSprint: Bool { drill.id == .sprint10 || drill.id == .sprint20 }

  var body: some View {
    VStack(alignment: .trailing, spacing: 4) {
      if isSprint {
        ForEach(TimingMethod.allCases) { method in
          record(for: method)
        }
      } else if let best = drill.personalBest(in: sessions) {
        Text("\(drill.formattedResult(best.result)) \(drill.unit)")
          .font(.caption.weight(.semibold).monospacedDigit())
          .foregroundStyle(AeroTheme.text)
          .accessibilityLabel("Personal best: \(drill.formattedResult(best.result)) \(drill.unit)")
      } else {
        Text("No record")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
      }
    }
    .frame(maxWidth: 116, alignment: .trailing)
  }

  @ViewBuilder
  private func record(for method: TimingMethod) -> some View {
    if let best = drill.personalBest(in: sessions, timingMethod: method) {
      Text("\(method.abbreviation) \(drill.formattedResult(best.result)) \(drill.unit)")
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(AeroTheme.text)
        .accessibilityLabel("\(method.title) personal best: \(drill.formattedResult(best.result)) \(drill.unit)")
    } else {
      Text("\(method.abbreviation) —")
        .font(.caption)
        .foregroundStyle(AeroTheme.muted)
        .accessibilityLabel("\(method.title) personal best not logged")
    }
  }
}

private struct DrillSummary: View {
  let drill: DrillDefinition
  let sessions: [DrillSession]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      DrillBests(drill: drill, sessions: sessions, prominent: true)
      Divider()
      LabeledContent {
        HStack(spacing: 8) {
          Text(drill.attribute.code)
            .font(.caption.weight(.bold))
            .foregroundStyle(drill.attribute.tint)
            .padding(7)
            .background(drill.attribute.tint.opacity(0.14), in: Circle())
          Text(drill.attribute.title)
        }
      } label: {
        Text("Skill")
      }
      LabeledContent("Logged attempts") {
        Text(sessions.count, format: .number)
          .monospacedDigit()
      }
    }
    .aeroCard()
  }
}

private struct DrillBests: View {
  let drill: DrillDefinition
  let sessions: [DrillSession]
  let prominent: Bool
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: prominent ? 10 : 4) {
      if prominent {
        Text("Personal best")
          .font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
      } else if !sessions.isEmpty {
        Text("Personal best")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }
      if !prominent, sessions.isEmpty {
        Text("No attempts yet")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      } else if drill.id == .sprint10 || drill.id == .sprint20 {
        let layout = typeSize >= .xxLarge
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
          : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        layout {
          ForEach(TimingMethod.allCases) { method in
            VStack(alignment: .leading, spacing: 2) {
              Text(method.title)
                .font(prominent ? .subheadline : .caption)
                .foregroundStyle(AeroTheme.muted)
              value(for: method)
            }
            .frame(maxWidth: prominent ? .infinity : nil, alignment: .leading)
            .accessibilityElement(children: .combine)
          }
        }
      } else {
        value(for: nil)
      }
    }
  }

  @ViewBuilder
  private func value(for method: TimingMethod?) -> some View {
    if let best = drill.personalBest(in: sessions, timingMethod: method) {
      let number = Text(drill.formattedResult(best.result))
        .font((prominent ? Font.title3 : .footnote).weight(.semibold).monospacedDigit())
      let unit = Text(drill.unit).font(.caption)
      Text("\(number) \(unit)")
        .foregroundStyle(prominent ? AeroTheme.accent : AeroTheme.text)
    } else {
      Text("Not logged")
        .font(prominent ? .callout : .caption)
        .foregroundStyle(AeroTheme.muted)
    }
  }
}

private struct DrillBenchmarkView: View {
  let drill: DrillDefinition
  let benchmark: DrillBenchmark
  let ages: ClosedRange<Int>

  private let tiers: [LocalizedStringKey] = ["Bronze", "Silver", "Gold", "Platinum"]

  var body: some View {
    DisclosureGroup {
      VStack(spacing: 10) {
        ForEach(benchmark.bands.indices, id: \.self) { index in
          let band = benchmark.bands[index]
          let poor = drill.formattedResult(band.poor)
          let good = drill.formattedResult(band.good)
          LabeledContent {
            if band.poor == band.good {
              Text("\(good) \(drill.unit)")
            } else {
              Text("\(poor)–\(good) \(drill.unit)")
            }
          } label: {
            Text(tiers[index])
          }
        }
      }
      .font(.subheadline)
      .monospacedDigit()
      .padding(.vertical, 8)
    } label: {
      Text("Reference benchmarks · \(ages.lowerBound)–\(ages.upperBound)")
        .font(.headline)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
  }
}

private struct DrillInstructions: View {
  let equipment: String
  let instructions: String

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("How to run it")
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 4) {
        Text("Equipment")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(AeroTheme.muted)
        Text(equipment)
          .font(.subheadline)
      }
      .accessibilityElement(children: .combine)
      Divider()
      Text(instructions)
        .font(.subheadline)
    }
    .aeroCard()
  }
}

private struct DrillPerformanceChart: View {
  let drill: DrillDefinition
  let sessions: [DrillSession]

  private var isSprint: Bool { drill.id == .sprint10 || drill.id == .sprint20 }

  var body: some View {
    let measuredSessions = sessions.filter { $0.protocolVersion == drill.protocolVersion }.reversed()
    VStack(alignment: .leading, spacing: 12) {
      Text("Measured history")
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)

      if measuredSessions.isEmpty {
        Label("Log an attempt to start your history.", systemImage: "chart.xyaxis.line")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
          .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
      } else {
        if drill.id == .coneSlalom || drill.id == .weakFootSlalom {
          Text("Best run, adjusted for cone touches")
            .font(.footnote)
            .foregroundStyle(AeroTheme.muted)
        }
        Chart(measuredSessions) { session in
          let result = session.result
          if let method = session.timingMethod {
            LineMark(
              x: .value("Date", session.performedAt),
              y: .value(drill.unit, result),
              series: .value("Timing method", method.title)
            )
            .symbol(.circle)
            .foregroundStyle(by: .value("Timing method", method.title))
            .accessibilityLabel("\(method.title), \(session.performedAt, format: .dateTime.month(.abbreviated).day().year())")
            .accessibilityValue("\(drill.formattedResult(result)) \(drill.unit)")
          } else {
            LineMark(
              x: .value("Date", session.performedAt),
              y: .value(drill.unit, result)
            )
            .symbol(.circle)
            .foregroundStyle(AeroTheme.accent)
            .accessibilityLabel("\(session.performedAt, format: .dateTime.month(.abbreviated).day().year())")
            .accessibilityValue("\(drill.formattedResult(result)) \(drill.unit)")
          }
        }
        .chartForegroundStyleScale([
          TimingMethod.handTimed.title: AeroTheme.actionFill,
          TimingMethod.electronic.title: AeroTheme.muted,
          TimingMethod.video.title: AeroTheme.accent
        ])
        .chartLegend(isSprint ? .visible : .hidden)
        .chartXAxis {
          AxisMarks(values: .automatic(desiredCount: 4)) { _ in
            AxisGridLine()
            AxisValueLabel(format: .dateTime.month(.abbreviated).day())
          }
        }
        .chartYAxis {
          AxisMarks { _ in
            AxisGridLine()
            AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2)))
          }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxisLabel(drill.unit)
        .frame(height: 190)
        .accessibilityLabel("Measured history")
        .accessibilityValue("\(measuredSessions.count) recorded attempts")
      }
    }
    .aeroCard()
  }
}

private struct DrillHistory: View {
  let drill: DrillDefinition
  let sessions: [DrillSession]
  let deleteError: String?
  let onEdit: (DrillSession) -> Void
  let onDelete: (DrillSession) -> Void

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 8) {
      Text("Attempt history")
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      if let deleteError {
        Text("Couldn’t delete attempt: \(deleteError)")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
      }
      if sessions.isEmpty {
        Text("No attempts yet")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
      }
      ForEach(sessions) { session in
        Divider()
        HStack(alignment: .top, spacing: 8) {
          VStack(alignment: .leading, spacing: 4) {
            Text("\(drill.formattedResult(session.result)) \(drill.unit)")
              .font(.headline.monospacedDigit())
            Text(session.performedAt, format: .dateTime.month(.abbreviated).day().year())
              .font(.footnote)
              .foregroundStyle(AeroTheme.muted)
            if let method = session.timingMethod {
              Text(method.title)
                .font(.footnote)
                .foregroundStyle(AeroTheme.muted)
            }
            if let version = session.visionVersion {
              Text("Reviewed in Aero Vision v\(version)")
                .font(.footnote)
                .foregroundStyle(AeroTheme.muted)
            } else if session.timingMethod == .video {
              Text("Manually edited · Video timing")
                .font(.footnote)
                .foregroundStyle(AeroTheme.muted)
            }
            if !session.notes.isEmpty {
              Text(session.notes)
                .font(.subheadline)
                .foregroundStyle(AeroTheme.muted)
                .padding(.top, 4)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityElement(children: .combine)

          Menu {
            Button {
              onEdit(session)
            } label: {
              Label("Edit Attempt", systemImage: "pencil")
            }
            Button(role: .destructive) {
              onDelete(session)
            } label: {
              Label("Delete Attempt", systemImage: "trash")
            }
          } label: {
            Image(systemName: "ellipsis.circle")
              .font(.title3)
              .foregroundStyle(AeroTheme.text)
              .frame(width: 44, height: 44)
              .contentShape(Rectangle())
          }
          .accessibilityLabel("Attempt actions for \(session.performedAt, format: .dateTime.month(.abbreviated).day().year())")
        }
      }
    }
    .aeroCard()
  }
}
