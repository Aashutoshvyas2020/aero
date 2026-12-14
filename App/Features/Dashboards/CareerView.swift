import Charts
import SwiftUI

struct CareerView: View {
  let store: AeroStore

  @Environment(\.calendar) private var environmentCalendar
  @Environment(\.timeZone) private var timeZone
  @State private var section: CareerSection = .objectives
  @State private var selectedMetric: CareerMetric = .position(.midfield)
  @State private var selectedRole: PositionRole = .midfield
  @State private var period: CareerPeriod = .thirtyDays

  private var calendar: Calendar {
    var calendar = environmentCalendar
    calendar.timeZone = timeZone
    return calendar
  }
  private var timelineRole: PositionRole? {
    guard let position = store.profile?.position else { return selectedRole }
    return position.role
  }

  private var timelineMetric: CareerMetric {
    if case .attribute = selectedMetric { return selectedMetric }
    return timelineRole.map(CareerMetric.position) ?? .attribute(.passing)
  }


  var body: some View {
    Group {
      if let profile = store.profile {
        let report = CareerReport(profile: profile, sessions: store.sessions, history: store.history,
                                  asOf: .now, catalog: DashboardCatalog.byID)
        let role = profile.position == nil ? selectedRole : profile.position.flatMap { $0.role }
        let selected = role.map(CareerMetric.position) ?? .attribute(.passing)
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            CareerProfileHeader(profile: profile, role: role, report: report, date: .now)
              .aeroCard()
            CareerMetrics(report: report)
            Picker("Career section", selection: $section) {
              ForEach(CareerSection.allCases) { section in Text(section.title).tag(section) }
            }
            .pickerStyle(.segmented)
            if section == .objectives {
              objectives(report: report, selectedPosition: selected)
            } else {
              timeline(report: report)
            }
          }
          .padding(.horizontal, AeroTheme.gutter)
          .padding(.top, 12)
          .padding(.bottom, 24)
          .frame(maxWidth: 560)
          .frame(maxWidth: .infinity)
        }
        .navigationTitle("Career Mode")
        .navigationBarTitleDisplayMode(.inline)
      } else {
        ContentUnavailableView("Career profile unavailable", systemImage: "person.crop.circle",
                               description: Text("Create a player profile to track development."))
          .navigationTitle("Career Mode")
          .navigationBarTitleDisplayMode(.inline)
      }
    }
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
  }

  private func objectives(report: CareerReport, selectedPosition: CareerMetric) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      if let record = report.latestRecord {
        CareerRecordBanner(record: record, drill: DashboardCatalog.byID[record.drillID], calendar: calendar)
          .aeroCard()
      }
      if let role = selectedPosition.positionRole {
        if store.profile?.position == nil {
          Picker("Position objective", selection: $selectedRole) {
            ForEach(PositionRole.allCases) { role in Text(role.title).tag(role) }
          }
          .pickerStyle(.menu)
        } else if store.profile?.position?.role == nil {
          Text("Position ratings are not available for goalkeepers.")
            .font(.footnote)
            .foregroundStyle(AeroTheme.muted)
        }
        CareerTrend(report: report, metric: selectedPosition, period: $period, calendar: calendar)
          .aeroCard()
        CareerTargetCard(report: report, metric: selectedPosition,
                         drill: report.target(for: selectedPosition).drillID)
          .aeroCard()
        CareerPositionSummary(role: role, report: report, isPreferred: store.profile?.position?.role == role)
          .aeroCard()
      } else {
        if store.profile?.position?.role == nil, store.profile?.position != nil {
          Text("Position ratings are not available for goalkeepers.")
            .font(.footnote)
            .foregroundStyle(AeroTheme.muted)
        }
        CareerTrend(report: report, metric: .attribute(.passing), period: $period, calendar: calendar)
          .aeroCard()
      }
      VStack(alignment: .leading, spacing: 12) {
        Text("Attribute objectives")
          .font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        ForEach(Attribute.allCases, id: \.self) { attribute in
          CareerTargetCard(report: report, metric: .attribute(attribute), drill: report.target(for: .attribute(attribute)).drillID)
          if attribute != .physical { Divider() }
        }
      }
      .aeroCard()
      CareerAchievements(report: report)
        .aeroCard()
    }
  }

  private func timeline(report: CareerReport) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker("Timeline rating", selection: Binding(get: { timelineMetric }, set: { selectedMetric = $0 })) {
        if let role = timelineRole {
          Text("\(role.title) OVR").tag(CareerMetric.position(role))
        }
        ForEach(Attribute.allCases, id: \.self) { attribute in
          Text(attribute.title).tag(CareerMetric.attribute(attribute))
        }
      }
      .pickerStyle(.menu)
      CareerTrend(report: report, metric: timelineMetric, period: $period, calendar: calendar)
        .aeroCard()
      VStack(alignment: .leading, spacing: 14) {
        Text("Career timeline")
          .font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        if report.timeline.isEmpty {
          Text("Log a drill to start your career history.")
            .foregroundStyle(AeroTheme.muted)
        } else {
          ForEach(report.timeline) { event in
            CareerTimelineRow(event: event, calendar: calendar)
            if event.id != report.timeline.last?.id { Divider() }
          }
        }
      }
      .aeroCard()
      CareerAchievements(report: report)
        .aeroCard()
    }
  }
}

private enum CareerSection: String, CaseIterable, Identifiable {
  case objectives, timeline
  var id: String { rawValue }
  var title: String { rawValue.capitalized }
}

private enum CareerPeriod: String, CaseIterable, Identifiable {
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

private extension CareerMetric {
  var positionRole: PositionRole? {
    if case .position(let role) = self { role } else { nil }
  }
}

private struct CareerProfileHeader: View {
  let profile: PlayerProfile
  let role: PositionRole?
  let report: CareerReport
  let date: Date

  private var ovr: CareerRatingPoint? {
    role.flatMap { report.latestPoint(for: .position($0)) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .center, spacing: 14) {
        Image(systemName: "person.crop.circle.fill")
          .font(.largeTitle)
          .foregroundStyle(AeroTheme.accent)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          let details = [profile.position?.title, profile.age(on: date).map { "Age \($0)" }].compactMap { $0 }
          Text(profile.name).font(.title2.weight(.bold))
          Text(details.isEmpty ? "Position not set" : details.joined(separator: " · "))
            .font(.subheadline)
            .foregroundStyle(AeroTheme.muted)
        }
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 2) {
          Text(ovr?.value.formatted() ?? "—")
            .font(.title.weight(.bold).monospacedDigit())
          Text("Est. OVR")
            .font(.caption.weight(.semibold))
            .foregroundStyle(AeroTheme.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Estimated overall rating")
        .accessibilityValue(ovr.map { "\($0.value) out of 99" } ?? "Not available")
      }
      if let ovr, ovr.referenceOnly {
        Text("Ages 16–17 reference only · not age-adjusted")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }
    }
  }
}

private struct CareerMetrics: View {
  let report: CareerReport

  private let columns = [GridItem(.flexible()), GridItem(.flexible())]

  var body: some View {
    LazyVGrid(columns: columns, spacing: 10) {
      metric("Sessions", value: report.sessions.count, symbol: "figure.soccer")
      metric("Personal records", value: report.personalRecords.count, symbol: "trophy")
      metric("Improvements", value: report.measurableAchievementCount, symbol: "arrow.up.right")
      metric("Drills logged", value: Set(report.sessions.map(\.drillID)).count, symbol: "checkmark.circle")
    }
  }

  private func metric(_ title: String, value: Int, symbol: String) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Label(title, systemImage: symbol)
        .font(.caption.weight(.medium))
        .foregroundStyle(AeroTheme.muted)
      Text(value, format: .number)
        .font(.title2.weight(.bold).monospacedDigit())
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .aeroCard()
    .accessibilityElement(children: .combine)
  }
}

private struct CareerRecordBanner: View {
  let record: CareerRecord
  let drill: DrillDefinition?
  let calendar: Calendar

  var body: some View {
    let dateStyle = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    VStack(alignment: .leading, spacing: 12) {
      Label("Personal record", systemImage: "trophy.fill")
        .font(.headline)
        .foregroundStyle(AeroTheme.accent)
      Text(drill?.title ?? record.drillID.rawValue)
        .font(.title3.weight(.semibold))
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Text(record.previousResult.map(format) ?? "First result")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
        Image(systemName: "arrow.right").font(.caption.weight(.bold)).accessibilityHidden(true)
        Text(format(record.result))
          .font(.title2.weight(.bold).monospacedDigit())
      }
      if let timingMethod = record.timingMethod {
        Text(timingMethod.title)
          .font(.caption.weight(.medium))
          .foregroundStyle(AeroTheme.muted)
      }
      if let previous = record.previousResult, let drill {
        let delta = abs(previous - record.result)
        Text("Improved by \(drill.formattedResult(delta)) \(drill.unit)")
          .font(.subheadline.weight(.semibold))
      } else {
        Text("First saved result")
          .font(.subheadline.weight(.semibold))
      }
      Text(record.date, format: dateStyle.month(.wide).day().year())
        .font(.caption)
        .foregroundStyle(AeroTheme.muted)
    }
    .accessibilityElement(children: .contain)
  }

  private func format(_ value: Double) -> String {
    guard let drill else { return value.formatted() }
    return "\(drill.formattedResult(value)) \(drill.unit)"
  }
}

private struct CareerTrend: View {
  let report: CareerReport
  let metric: CareerMetric
  @Binding var period: CareerPeriod
  let calendar: Calendar
  @ScaledMetric(relativeTo: .caption) private var chartHeight = 180.0

  private var matching: [CareerRatingPoint] {
    let points = report.comparablePoints(for: metric)
    guard let days = period.days, !points.isEmpty,
          let cutoff = calendar.date(byAdding: .day, value: -days, to: .now) else { return points }
    return points.filter { $0.date >= cutoff }
  }

  var body: some View {
    let dateStyle = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    VStack(alignment: .leading, spacing: 12) {
      Text("Long-term progression")
        .font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      HStack(alignment: .firstTextBaseline) {
        Text(metric.title)
          .font(.headline)
        Spacer(minLength: 8)
        if let latest = matching.last {
          Text(latest.value, format: .number)
            .font(.title.weight(.bold).monospacedDigit())
          Text("/ 99").font(.caption).foregroundStyle(AeroTheme.muted)
        }
      }
      Picker("Progress period", selection: $period) {
        ForEach(CareerPeriod.allCases) { choice in Text(choice.title).tag(choice) }
      }
      .pickerStyle(.segmented)
      if let latest = matching.last {
        if let first = matching.first, matching.count > 1 {
          let change = latest.value - first.value
          Text("\(change == 0 ? "No change" : "\(change > 0 ? "+" : "")\(change) points") since \(first.date, format: dateStyle.month(.abbreviated).day().year())")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
        } else {
          Text("Log another complete assessment to see a trend.")
            .font(.subheadline)
            .foregroundStyle(AeroTheme.muted)
        }
        Chart {
          ForEach(matching) { point in
            LineMark(x: .value("Date", point.date), y: .value(metric.title, point.value))
              .foregroundStyle(AeroTheme.accent)
              .interpolationMethod(.linear)
            PointMark(x: .value("Date", point.date), y: .value(metric.title, point.value))
              .foregroundStyle(AeroTheme.accent)
              .accessibilityLabel(Text(point.date, format: dateStyle.month(.wide).day().year()))
              .accessibilityValue(Text("\(metric.title): \(point.value) of 99"))
          }
          if let current = report.comparablePoints(for: metric).last?.value, current < 99 {
            let target = current + 1
            RuleMark(y: .value("Next target", target))
              .foregroundStyle(AeroTheme.muted.opacity(0.7))
              .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
              .annotation(position: .top, alignment: .trailing) {
                Text("Next · \(target)").font(.caption2.weight(.semibold)).foregroundStyle(AeroTheme.muted)
              }
          }
        }
        .chartYScale(domain: 0...99)
        .frame(height: chartHeight)
        .accessibilityLabel("\(metric.title) rating history, from 0 to 99")
        Text("\(latest.referenceOnly ? "Ages 16–17 reference" : "Age-eligible") · \(latest.timingMethod?.title ?? "No sprint timing") · Model \(latest.version)")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
      } else {
        Text("A comparable complete rating is needed to show this trend.")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
      }
    }
  }
}

private struct CareerTargetCard: View {
  let report: CareerReport
  let metric: CareerMetric
  let drill: DrillID?

  private var target: CareerTarget { report.target(for: metric) }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text(metric.title).font(.headline)
        Spacer(minLength: 8)
        Text(target.current.map(String.init) ?? "—")
          .font(.title3.weight(.bold).monospacedDigit())
        if target.next != nil { Text("→ \(target.next!)").font(.subheadline.weight(.semibold)).foregroundStyle(AeroTheme.muted) }
      }
      if let progress = target.progress {
        ProgressView(value: progress)
          .tint(AeroTheme.accent)
          .accessibilityLabel("\(metric.title) progress")
          .accessibilityValue(Text("\(target.current ?? 0) of 99"))
        Text(target.next.map { "\(target.current ?? 0) of 99 · next point \($0)" }
             ?? "\(target.current ?? 0) of 99 · top of scale")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
      } else {
        Text("Complete all assessments for a comparable rating.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }
      if let drill, let definition = DashboardCatalog.byID[drill] {
        NavigationLink(value: drill) {
          Label("Train \(definition.title)", systemImage: "arrow.up.right")
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
      } else if target.next == nil, target.current == 99 {
        Label("Top of current rating scale", systemImage: "checkmark.circle.fill")
          .font(.footnote.weight(.medium))
          .foregroundStyle(AeroTheme.muted)
      }
    }
  }
}

private struct CareerPositionSummary: View {
  let role: PositionRole
  let report: CareerReport
  let isPreferred: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Position")
        .font(.title3.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(role.title).font(.headline)
          Text("\(isPreferred ? "Preferred position" : "Objective position") · estimated from training attributes")
            .font(.footnote).foregroundStyle(AeroTheme.muted)
        }
        Spacer()
        if let point = report.latestPoint(for: .position(role)) {
          Text(point.value, format: .number)
            .font(.title2.weight(.bold).monospacedDigit())
        }
      }
    }
  }
}

private struct CareerTimelineRow: View {
  let event: CareerTimelineEvent
  let calendar: Calendar

  var body: some View {
    let dateStyle = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    VStack(alignment: .leading, spacing: 7) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(event.session.performedAt, format: dateStyle.month(.abbreviated).day().year())
          .font(.caption.weight(.medium))
          .foregroundStyle(AeroTheme.muted)
        Spacer(minLength: 0)
        if event.personalRecord != nil {
          Label("Personal record", systemImage: "trophy.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(AeroTheme.accent)
        }
      }
      if let drill = DashboardCatalog.byID[event.session.drillID] {
        Text(drill.title).font(.headline)
        Text("\(drill.formattedResult(event.session.result)) \(drill.unit)")
          .font(.subheadline.monospacedDigit())
        if let method = event.session.timingMethod {
          Text(method.title).font(.caption).foregroundStyle(AeroTheme.muted)
        }
        NavigationLink(value: event.session.drillID) {
          Label("Improve \(drill.title)", systemImage: "arrow.up.right")
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
      }
      ForEach(event.ratingImprovements) { improvement in
        HStack(spacing: 6) {
          Image(systemName: "arrow.up.right.circle.fill").foregroundStyle(AeroTheme.accent)
          Text("\(improvement.metric.title) \(improvement.previousValue) → \(improvement.value)")
            .font(.footnote.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
      }
      if let point = event.ratingPoint {
        Text("\(point.metric.title) \(point.value) · Model \(point.version) · \(point.referenceOnly ? "Reference only" : "Age-eligible")")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
      }
    }
  }
}

private struct CareerAchievements: View {
  let report: CareerReport

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label("Measured improvements", systemImage: "rosette")
        .font(.title3.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      let records = report.timeline.filter { $0.personalRecord?.improvement != nil }
      if let first = records.last {
        achievement("First personal best improved", date: first.session.performedAt)
      }
      if let baseline = report.ratingPoints.first {
        achievement("All 11 assessments completed", date: baseline.date)
      }
      if let milestone = report.timeline.last(where: { event in
        event.ratingImprovements.contains { $0.value / 10 > $0.previousValue / 10 }
      }), let change = milestone.ratingImprovements.first(where: { $0.value / 10 > $0.previousValue / 10 }) {
        achievement("\(change.metric.title) reached \(change.value / 10 * 10)", date: milestone.session.performedAt)
      }
      if report.ratingPoints.isEmpty && records.isEmpty {
        Text("Beat a personal best or complete all 11 drills to earn your first achievement.")
          .font(.subheadline).foregroundStyle(AeroTheme.muted)
      }
      if !report.personalRecords.isEmpty {
        Divider()
        DisclosureGroup("Personal records") {
          ForEach(report.personalRecords) { record in
            if let drill = DashboardCatalog.byID[record.drillID] {
              LabeledContent {
                Text("\(drill.formattedResult(record.result)) \(drill.unit)").monospacedDigit()
              } label: {
                Text(drill.title)
                if let method = record.timingMethod { Text(method.title) }
              }
              .padding(.vertical, 6).font(.subheadline)
            }
          }
        }
        .frame(minHeight: 44)
      }
    }
  }

  private func achievement(_ title: String, date: Date) -> some View {
    HStack {
      Image(systemName: "checkmark.circle.fill").foregroundStyle(AeroTheme.accent)
      Text(title)
      Spacer(minLength: 4)
      Text(date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(AeroTheme.muted)
    }
    .font(.subheadline)
    .accessibilityElement(children: .combine)
  }
}
