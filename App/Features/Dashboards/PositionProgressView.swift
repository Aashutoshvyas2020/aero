import Charts
import SwiftUI

struct PositionProgressView: View {
  let history: [PositionRatingSnapshot]

  @Environment(\.calendar) private var environmentCalendar
  @Environment(\.timeZone) private var timeZone
  @State private var metric: ProgressMetric = .position
  @State private var selectedRole: PositionRole
  @State private var selectedAttribute: Attribute = .passing
  @State private var period: RatingPeriod = .thirtyDays
  @ScaledMetric(relativeTo: .caption) private var chartHeight = 190.0

  private var calendar: Calendar {
    var calendar = environmentCalendar
    calendar.timeZone = timeZone
    return calendar
  }

  init(history: [PositionRatingSnapshot], preferred: PositionRole?) {
    self.history = history
    _selectedRole = State(initialValue: preferred ?? .midfield)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Rating history")
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)

      Picker("History type", selection: $metric) {
        ForEach(ProgressMetric.allCases) { option in
          Text(option.title).tag(option)
        }
      }
      .pickerStyle(.segmented)

      if metric == .position {
        Picker("Position", selection: $selectedRole) {
          ForEach(PositionRole.allCases) { role in
            Text(role.title).tag(role)
          }
        }
        .pickerStyle(.menu)
      } else {
        Picker("Attribute", selection: $selectedAttribute) {
          ForEach(Attribute.allCases) { attribute in
            Text(attribute.title).tag(attribute)
          }
        }
        .pickerStyle(.menu)
      }

      historyContent
    }
    .font(.subheadline)
    .frame(maxWidth: .infinity, alignment: .leading)
    .aeroCard()
  }

  @ViewBuilder
  private var historyContent: some View {
    let recorded = recordedPoints
    if let latest = recorded.first {
      let points = trendPoints(in: recorded, for: latest)
      let dateFormat = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(latest.value, format: .number)
            .font(.system(size: 42, weight: .bold, design: .rounded))
            .monospacedDigit()
            .accessibilityLabel("Latest rating \(latest.value)")
          Text("out of 99")
            .font(.subheadline)
            .foregroundStyle(AeroTheme.muted)
          Spacer(minLength: 0)
          Text(latest.date, format: dateFormat.month(.abbreviated).day())
            .font(.caption)
            .foregroundStyle(AeroTheme.muted)
        }
        if latest.referenceOnly {
          Text("Ages 16–17 reference · not age-adjusted")
            .font(.caption)
            .foregroundStyle(AeroTheme.muted)
        }

        Picker("Rating period", selection: $period) {
          ForEach(RatingPeriod.allCases) { period in
            Text(period.title).tag(period)
          }
        }
        .pickerStyle(.segmented)

        if points.count > 1, let first = points.first {
          let change = latest.value - first.value
          let delta = change == 0 ? "No change" : "\(change > 0 ? "+" : "")\(change) \(abs(change) == 1 ? "point" : "points")"
          Text("\(delta) since \(first.date, format: dateFormat.month(.abbreviated).day().year())")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
        } else {
          Text("Log another result to see a trend.")
            .font(.subheadline)
            .foregroundStyle(AeroTheme.muted)
        }

        LabeledContent("Model version", value: latest.version)
        if needsTiming {
          LabeledContent("Sprint timing", value: latest.timingMethod?.title ?? "Not recorded")
        }

        if points.count > 1 {
          Chart(points) { point in
            LineMark(
              x: .value("Date", point.date),
              y: .value("Rating", point.value)
            )
            .symbol(.circle)
            .foregroundStyle(AeroTheme.accent)
            .accessibilityLabel(Text(point.date, format: dateFormat.month(.wide).day().year().hour().minute()))
            .accessibilityValue(Text("Rating: \(point.value)"))
          }
          .chartYScale(domain: scoreRange(points))
          .frame(height: chartHeight)
          .accessibilityLabel("\(selectedTitle) rating history, \(points.count) recorded values")
        }
        if recorded.count > points.count {
          Text(needsTiming ? "Trends compare the same rating model, age group and sprint timing." :
                 "Trends compare the same rating model and age group.")
            .font(.footnote).foregroundStyle(AeroTheme.muted)
        }
        DisclosureGroup("All recorded values (\(recorded.count))") {
          LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(recorded) { point in
              LabeledContent {
                Text(point.value, format: .number).monospacedDigit()
              } label: {
                VStack(alignment: .leading) {
                  Text(point.date, format: dateFormat.month(.abbreviated).day().year().hour().minute())
                  Text("Model \(point.version) · \(point.referenceOnly ? "Reference only" : "Ages 16–17") · \(point.timingMethod?.title ?? "No sprint timing")")
                    .font(.caption).foregroundStyle(AeroTheme.muted)
                }
              }
            }
          }
          .padding(.top, 8)
        }
        .font(.subheadline)
      }
    } else {
      Text(metric == .position ? "Finish all 11 assessments to start your position history." : "Log a \(selectedAttribute.title.lowercased()) drill to start tracking this skill.")
        .foregroundStyle(AeroTheme.muted)
    }
  }

  private func scoreRange(_ points: [ProgressPoint]) -> ClosedRange<Int> {
    let values = points.lazy.map(\.value)
    return max(0, (values.min() ?? 0) - 5)...min(99, (values.max() ?? 99) + 5)
  }

  private var selectedTitle: String {
    metric == .position ? selectedRole.title : selectedAttribute.title
  }

  private var recordedPoints: [ProgressPoint] {
    history.compactMap { snapshot in
      guard snapshot.date <= .now, let value = value(in: snapshot) else { return nil }
      return ProgressPoint(id: snapshot.id, date: snapshot.date, value: value,
                           version: snapshot.version, referenceOnly: snapshot.referenceOnly,
                           timingMethod: snapshot.timingMethod)
    }
  }

  private var needsTiming: Bool { metric == .position || selectedAttribute == .speed }

  private func trendPoints(in recorded: [ProgressPoint], for latest: ProgressPoint) -> [ProgressPoint] {
    guard !needsTiming || latest.timingMethod != nil else { return [latest] }
    let cutoff = period.days.flatMap { calendar.date(byAdding: .day, value: -$0, to: latest.date) }
    let matching = recorded.filter { point in
      point.version == latest.version && point.referenceOnly == latest.referenceOnly
        && (!needsTiming || point.timingMethod == latest.timingMethod)
        && (cutoff.map { point.date >= $0 } ?? true)
    }
    return Array(matching.reversed())
  }

  private func value(in snapshot: PositionRatingSnapshot) -> Int? {
    metric == .position ? snapshot.positions[selectedRole] : snapshot.attributes[selectedAttribute]
  }
}

private enum ProgressMetric: String, CaseIterable, Identifiable {
  case position, attribute

  var id: String { rawValue }
  var title: String { rawValue.capitalized }
}

private enum RatingPeriod: String, CaseIterable, Identifiable {
  case sevenDays, thirtyDays, ninetyDays, all

  var id: String { rawValue }
  var title: String {
    switch self {
    case .sevenDays: "7D"
    case .thirtyDays: "30D"
    case .ninetyDays: "90D"
    case .all: "All"
    }
  }
  var days: Int? {
    switch self {
    case .sevenDays: 7
    case .thirtyDays: 30
    case .ninetyDays: 90
    case .all: nil
    }
  }
}

private struct ProgressPoint: Identifiable {
  let id: UUID
  let date: Date
  let value: Int
  let version: String
  let referenceOnly: Bool
  let timingMethod: TimingMethod?
}
