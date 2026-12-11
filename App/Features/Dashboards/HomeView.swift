import SwiftUI

struct HomeView: View {
  let profile: PlayerProfile
  let sessions: [DrillSession]
  let openDrills: () -> Void

  @Environment(\.calendar) private var environmentCalendar
  @Environment(\.timeZone) private var timeZone

  private var calendar: Calendar {
    var calendar = environmentCalendar
    calendar.timeZone = timeZone
    return calendar
  }

  var body: some View {
    let calendar = self.calendar
    ScrollView {
      TimelineView(DashboardDaySchedule(calendar: calendar)) { _ in
        let now = Date.now
        let completed = TrainingActivity.coveredDrills(in: sessions, asOf: now, catalog: DashboardCatalog.byID)
        let rating = AeroRating.snapshot(for: profile, sessions: sessions, asOf: now)
        let scores = rating?.attributes.compactMapValues {
          $0.scoredDrills > 0 ? $0.value?.displayed : nil
        } ?? [:]
        let overall = scores.isEmpty ? nil : rating?.overall?.displayed
        VStack(alignment: .leading, spacing: 18) {
          HomeHeader(profile: profile, date: now)
          OverallRatingGraph(score: overall)
          HomeAttributes(scores: scores, completed: completed)
        }
        .padding(.horizontal, AeroTheme.gutter)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
      }
    }
    .safeAreaBar(edge: .bottom, spacing: 0) {
      Button(action: openDrills) {
        HStack(spacing: 8) {
          Text("Choose a Drill")
          Image(systemName: "arrow.forward")
            .accessibilityHidden(true)
        }
        .font(.headline)
        .multilineTextAlignment(.center)
        .foregroundStyle(AeroTheme.ink)
        .frame(maxWidth: .infinity, minHeight: 44)
      }
      .buttonStyle(.glassProminent)
      .buttonBorderShape(.capsule)
      .tint(AeroTheme.actionFill)
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.vertical, 8)
      .frame(maxWidth: 520)
      .frame(maxWidth: .infinity)
    }
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle("Home")
    .toolbar(.hidden, for: .navigationBar)
  }
}

private struct HomeHeader: View {
  let profile: PlayerProfile
  let date: Date

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(profile.name)
        .font(AeroTheme.display())
        .accessibilityAddTraits(.isHeader)
        .fixedSize(horizontal: false, vertical: true)
      Group {
        if let position = profile.position, let age = profile.age(on: date) {
          Text("\(position.title) · Age \(age)")
        } else if let position = profile.position {
          Text(position.title)
        } else if let age = profile.age(on: date) {
          Text("Age \(age)")
        }
      }
      .font(AeroTheme.body(.subheadline))
      .foregroundStyle(AeroTheme.muted)
    }
  }
}

private struct HomeAttributes: View {
  let scores: [Attribute: Int]
  let completed: Set<DrillID>
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let columns = Array(
      repeating: GridItem(.flexible(), spacing: 16, alignment: .top),
      count: typeSize >= .xxLarge ? 1 : 2
    )
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .firstTextBaseline) {
        Text("Attributes")
          .font(AeroTheme.display(.title3))
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        Text("0–99")
          .font(.footnote.monospacedDigit())
          .foregroundStyle(AeroTheme.muted)
          .accessibilityHidden(true)
      }

      AttributeDiagram(scores: scores)
      Divider()

      LazyVGrid(columns: columns, spacing: 14) {
        ForEach(Attribute.allCases) { attribute in
          let drills = DashboardCatalog.byAttribute[attribute, default: []]
          AttributeKeyRow(
            attribute: attribute,
            score: scores[attribute],
            logged: drills.count { completed.contains($0.id) },
            total: drills.count
          )
        }
      }
      if scores.count < Attribute.allCases.count {
        Text("— Not rated")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
          .accessibilityHidden(true)
      }
    }
    .aeroCard()
  }
}

private struct AttributeKeyRow: View {
  let attribute: Attribute
  let score: Int?
  let logged: Int
  let total: Int
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      VStack(alignment: .leading, spacing: 3) {
        Text(attribute.title)
          .font(.subheadline.weight(.semibold))
        Text("\(attribute.code) · \(logged)/\(total) logged")
          .font(.caption.monospacedDigit())
          .foregroundStyle(AeroTheme.muted)
      }
      .fixedSize(horizontal: false, vertical: true)
      .layoutPriority(1)
      Spacer(minLength: 0)
      if let score {
        Text(score, format: .number)
          .font(.headline.monospacedDigit())
          .fixedSize()
          .contentTransition(reduceMotion ? .identity : .numericText(value: Double(score)))
          .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: score)
      } else {
        Text("—")
          .font(.headline)
          .foregroundStyle(AeroTheme.muted)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(attribute.title))
    .accessibilityValue(score.map { Text("Score \($0) out of 99. \(logged) of \(total) drills logged.") }
      ?? Text("Not rated. \(logged) of \(total) drills logged."))
  }
}

enum DashboardCatalog {
  static let byID = Dictionary(uniqueKeysWithValues: DrillDefinition.catalog.map { ($0.id, $0) })
  static let byAttribute = Dictionary(grouping: DrillDefinition.catalog, by: \.attribute)
}

struct DashboardDaySchedule: TimelineSchedule {
  let calendar: Calendar

  func entries(from startDate: Date, mode: Mode) -> some Sequence<Date> {
    sequence(first: startDate) {
      calendar.dateInterval(of: .day, for: $0)?.end
    }
  }
}
