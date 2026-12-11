import Accessibility
import SwiftUI

struct DrillsView: View {
  let store: AeroStore
  let transition: Namespace.ID
  @State private var selection: Attribute?

  private static let drillsByAttribute = Dictionary(grouping: DrillDefinition.catalog, by: \.attribute)

  private var visibleDrills: [DrillDefinition] {
    guard let selection else { return DrillDefinition.catalog }
    return Self.drillsByAttribute[selection] ?? []
  }

  var body: some View {
    let sessionsByDrill = Dictionary(grouping: store.sessions, by: \.drillID)
    let drills = visibleDrills
    List {
      AeroFilter(selection: $selection)
        .listRowBackground(AeroTheme.background)
        .listRowSeparator(.hidden)

      Section {
        ForEach(drills) { drill in
          NavigationLink(value: drill.id) {
            DrillRow(drill: drill, sessions: sessionsByDrill[drill.id] ?? [])
          }
          .matchedTransitionSource(id: drill.id, in: transition)
          .listRowBackground(AeroTheme.background)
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
  }
}

struct DrillDetailView: View {
  let drill: DrillDefinition
  let store: AeroStore

  @State private var attemptSheet: AttemptSheet?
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
        if let profile = store.profile,
           let configuration = AeroRating.configuration(for: profile, asOf: .now),
           configuration.protocolVersion == drill.protocolVersion,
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
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.vertical, 10)
    }
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle(drill.title)
    .navigationBarTitleDisplayMode(.inline)
    .sensoryFeedback(.success, trigger: savedAttempt) { _, newValue in newValue != nil }
    .sheet(item: $attemptSheet, onDismiss: {
      if let savedAttempt {
        let result = drill.formattedResult(savedAttempt.result)
        let unit = drill.unit == "s" ? String(localized: "seconds") : drill.unit
        AccessibilityNotification.Announcement(String(localized: "Attempt saved. Result: \(result) \(unit).")).post()
      }
    }) { sheet in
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
    VStack(alignment: .leading, spacing: 4) {
      Text(drill.title)
        .font(.headline)
      Text(drill.attribute.title)
        .font(.caption)
        .foregroundStyle(AeroTheme.muted)
      DrillBests(drill: drill, sessions: sessions, prominent: false)
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

private struct DrillSummary: View {
  let drill: DrillDefinition
  let sessions: [DrillSession]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      DrillBests(drill: drill, sessions: sessions, prominent: true)
      Divider()
      LabeledContent("Attribute") { Text(drill.attribute.title) }
      LabeledContent("Logged attempts") {
        Text(sessions.count, format: .number)
          .monospacedDigit()
      }
    }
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
  }
}
