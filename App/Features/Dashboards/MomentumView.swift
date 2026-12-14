import Charts
import SwiftUI

struct MomentumView: View {
  let store: AeroStore
  let history: [PositionRatingSnapshot]
  let preferred: PositionRole?

  @Environment(\.calendar) private var environmentCalendar
  @Environment(\.timeZone) private var timeZone

  private var calendar: Calendar {
    var calendar = environmentCalendar
    calendar.timeZone = timeZone
    return calendar
  }

  var body: some View {
    let calendar = self.calendar
    let activity = TrainingActivity(sessions: store.sessions, now: .now, calendar: calendar, catalog: DashboardCatalog.byID)
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        VStack(spacing: 12) {
          NavigationLink {
            CareerView(store: store)
          } label: {
            developmentRow("Career Mode", symbol: "chart.xyaxis.line", detail: "Goals, records and milestones")
          }
          Divider()
          NavigationLink {
            ScoutReportView(store: store)
          } label: {
            developmentRow("Scout Report", symbol: "text.document", detail: "Review and share your results")
          }
        }
        .buttonStyle(.plain)
        .aeroCard()
        TrainingConsistency(streak: activity.streak, days: activity.trainingDays,
                            lastTrained: activity.lastTrained, calendar: calendar)
          .aeroCard()
        PositionProgressView(history: history, preferred: preferred)
        WeeklyTraining(weeks: activity.weeks, calendar: calendar)
          .aeroCard()
        MonthlyTraining(drills: activity.monthlyDrillCount, sessions: activity.monthlySessionCount)
          .aeroCard()
        PerformanceBreakdown(activity: activity, calendar: calendar)
          .aeroCard()
      }
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.top, 12)
      .padding(.bottom, 24)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
    }
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle("Progress")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func developmentRow(_ title: String, symbol: String, detail: String) -> some View {
    HStack(spacing: 14) {
      Image(systemName: symbol)
        .font(.title3.weight(.medium))
        .foregroundStyle(AeroTheme.accent)
        .frame(width: 42, height: 42)
        .background(AeroTheme.actionFill.opacity(0.12), in: Circle())
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline)
        Text(detail).font(.footnote).foregroundStyle(AeroTheme.muted)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(AeroTheme.muted)
    }
    .frame(minHeight: 46)
    .contentShape(.rect)
  }
}

private struct TrainingConsistency: View {
  let streak: Int
  let days: Int
  let lastTrained: Date?
  let calendar: Calendar

  var body: some View {
    let dateFormat = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline) {
        Text("Training streak")
          .font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        Spacer()
        Text("\(streak)")
          .font(.system(size: 38, weight: .bold, design: .rounded))
          .monospacedDigit()
        Text(streak == 1 ? "day" : "days")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
      }
      HStack(spacing: 8) {
        Image(systemName: "flame.fill")
          .foregroundStyle(AeroTheme.accent)
        Text("\(days) training days")
          .font(.subheadline.weight(.medium))
        Spacer()
        if let lastTrained {
          Text(lastTrained, format: dateFormat.month(.abbreviated).day())
            .font(.caption)
            .foregroundStyle(AeroTheme.muted)
        } else {
          Text("Start today")
            .font(.caption)
            .foregroundStyle(AeroTheme.muted)
        }
      }
    }
  }
}

private struct MonthlyTraining: View {
  let drills: Int
  let sessions: Int

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("This month")
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      LabeledContent("Unique drills logged") { Text(drills, format: .number) }
      LabeledContent("Sessions logged") { Text(sessions, format: .number) }
    }
    .font(.subheadline)
    .monospacedDigit()
  }
}

private struct WeeklyTraining: View {
  let weeks: [TrainingActivity.Week]
  let calendar: Calendar

  @ScaledMetric(relativeTo: .caption) private var height = 172.0

  var body: some View {
    let dateFormat = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    VStack(alignment: .leading, spacing: 10) {
      Text("Weekly activity")
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      Text("Last six weeks")
        .font(.subheadline)
        .foregroundStyle(AeroTheme.muted)
      if weeks.contains(where: { $0.sessionCount > 0 }) {
        Chart(weeks) { week in
          BarMark(
            x: .value("Week starting", week.start.formatted(dateFormat.month(.abbreviated).day())),
            y: .value("Sessions", week.sessionCount)
          )
          .foregroundStyle(AeroTheme.accent)
          .cornerRadius(3)
          .accessibilityLabel(Text("Week of \(week.start, format: dateFormat.month(.wide).day().year())"))
          .accessibilityValue(Text("Sessions: \(week.sessionCount)"))
        }
        .chartYScale(domain: .automatic(includesZero: true))
        .chartYAxis {
          AxisMarks(values: .automatic(minimumStride: 1.0, desiredCount: 4)) {
            AxisGridLine()
              .foregroundStyle(AeroTheme.muted.opacity(0.28))
            AxisValueLabel()
              .foregroundStyle(AeroTheme.muted)
          }
        }
        .chartYAxisLabel {
          Text("Sessions")
            .font(.caption)
            .foregroundStyle(AeroTheme.muted)
        }
        .frame(height: height)
        .accessibilityLabel("Weekly training activity")
      } else {
        Text("No sessions in this period")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
      }
    }
  }
}

private struct PerformanceBreakdown: View {
  let activity: TrainingActivity
  let calendar: Calendar

  @State private var selection: Attribute?

  var body: some View {
    let drills = selection.map { DashboardCatalog.byAttribute[$0, default: []] } ?? DrillDefinition.catalog
    let drillsByAttribute = Dictionary(grouping: drills.lazy.filter { activity.hasResults(for: $0.id) },
                                      by: \.attribute)
    let attributes = Attribute.allCases.filter { drillsByAttribute[$0] != nil }
    LazyVStack(alignment: .leading, spacing: 12) {
      Text("Performance by drill")
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      AeroFilter(selection: $selection)
      if attributes.isEmpty {
        Text("No results yet")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
      }
      ForEach(attributes) { attribute in
        VStack(alignment: .leading, spacing: 8) {
          Text(attribute.title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
          ForEach(drillsByAttribute[attribute, default: []]) { drill in
            DrillHistory(drill: drill, activity: activity, calendar: calendar)
          }
        }
      }
    }
  }
}

private struct DrillHistory: View {
  let drill: DrillDefinition
  let activity: TrainingActivity
  let calendar: Calendar

  var body: some View {
    let methods = TimingMethod.allCases.filter { !activity.sessions(for: drill.id, timingMethod: $0).isEmpty }
    VStack(alignment: .leading, spacing: 8) {
      Divider()
      Text(drill.title)
        .font(.subheadline.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      if methods.isEmpty {
        ResultHistory(drill: drill, method: nil, sessions: activity.sessions(for: drill.id), calendar: calendar)
      } else {
        ForEach(methods) { method in
          ResultHistory(drill: drill, method: method, sessions: activity.sessions(for: drill.id, timingMethod: method),
                        calendar: calendar)
        }
      }
    }
  }
}

private struct ResultHistory: View {
  let drill: DrillDefinition
  let method: TimingMethod?
  let sessions: [DrillSession]
  let calendar: Calendar

  @ScaledMetric(relativeTo: .caption) private var height = 126.0

  var body: some View {
    let dateFormat = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    VStack(alignment: .leading, spacing: 6) {
      if let method {
        Text(method.title)
          .font(.footnote.weight(.semibold))
      }
      if sessions.count > 1 {
        Text(drill.lowerIsBetter ? "Lower is better" : "Higher is better")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
        Chart(sessions) { session in
          PointMark(
            x: .value("Session date", session.performedAt),
            y: .value("Result", session.result)
          )
          .foregroundStyle(AeroTheme.accent)
          .accessibilityLabel(Text(session.performedAt, format: dateFormat.month(.wide).day().year().hour().minute()))
          .accessibilityValue(Text("\(drill.formattedResult(session.result)) \(drill.unit)"))
        }
        .chartXAxis {
          AxisMarks(values: .automatic(desiredCount: 3)) { value in
            AxisTick().foregroundStyle(AeroTheme.muted.opacity(0.45))
            AxisValueLabel {
              if let date = value.as(Date.self) {
                Text(date, format: dateFormat.month(.abbreviated).day())
                  .font(.caption)
                  .foregroundStyle(AeroTheme.muted)
              }
            }
          }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis {
          AxisMarks(values: .automatic(desiredCount: 4)) {
            AxisGridLine().foregroundStyle(AeroTheme.muted.opacity(0.24))
            AxisValueLabel().foregroundStyle(AeroTheme.muted)
          }
        }
        .chartYAxisLabel {
          Text(drill.unit)
            .font(.caption)
            .foregroundStyle(AeroTheme.muted)
        }
        .frame(height: height)
        .accessibilityLabel(method.map { Text("\(drill.title), \($0.title) result history") }
                            ?? Text("\(drill.title) result history"))
      } else if let session = sessions.first {
        Text("Result: \(drill.formattedResult(session.result)) \(drill.unit)")
          .font(.subheadline.weight(.semibold))
          .monospacedDigit()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
