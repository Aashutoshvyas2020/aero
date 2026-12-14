import SwiftUI

struct TrainingPlanView: View {
  let store: AeroStore
  let rating: AeroRating
  let plan: [RecommendedDrill]
  @Binding var objective: TrainingObjective
  let inProgress: Bool
  let completed: Set<DrillID>
  let start: (TrainingRun) -> Void

  @Environment(\.calendar) private var environmentCalendar
  @Environment(\.timeZone) private var timeZone
  @State private var selectedDay: Date?
  @State private var showHistory = false
  private struct DrillChoice: Identifiable {
    let replacing: DrillID?
    var id: DrillID? { replacing }
  }

  @State private var choice: DrillChoice?
  @State private var showingPreferences = false
  @State private var showingError = false
  @State private var errorMessage = ""

  private var calendar: Calendar {
    var calendar = environmentCalendar
    calendar.timeZone = timeZone
    return calendar
  }

  private var validSessions: [DrillSession] {
    store.sessions.filter { session in
      guard session.performedAt <= .now, let drill = DashboardCatalog.byID[session.drillID] else { return false }
      return (try? session.validate(against: drill)) != nil
    }
  }

  private var profile: PlayerProfile { store.profile ?? PlayerProfile() }
  private var preferences: WeeklyPreferences? { store.profile?.weekly }

  private var plannedDate: Date {
    if let selectedDay, !showHistory, !inProgress, days.contains(selectedDay) { return selectedDay }
    guard let preferences,
          let date = WeeklyPlanner.scheduledDate(preferences: preferences, from: .now, calendar: calendar) else {
      return calendar.startOfDay(for: .now)
    }
    return date
  }

  private var sessionPlan: [RecommendedDrill] {
    guard !inProgress, preferences != nil, selectedDay != nil, !showHistory else { return plan }
    return planForDay(plannedDate)
  }

  private func planForDay(_ day: Date) -> [RecommendedDrill] {
    WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: store.sessions,
                              objective: objective, date: .now, calendar: calendar, on: day)
  }

  private var sessionsByDay: [Date: [DrillSession]] {
    Dictionary(grouping: validSessions) { calendar.startOfDay(for: $0.performedAt) }
  }

  private var days: [Date] {
    let today = calendar.startOfDay(for: .now)
    let offset = showHistory || preferences == nil ? -6 : 0
    return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 + offset, to: today) }
  }

  private var target: PositionRole? { sessionPlan.first?.role }
  private var duration: Int { sessionPlan.reduce(0) { $0 + $1.id.minutes } }

  var body: some View {
    let calendar = self.calendar
    let sessionsByDay = self.sessionsByDay
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        trainingWeek(calendar: calendar, sessionsByDay: sessionsByDay)
        if let selectedDay, let daySessions = sessionsByDay[selectedDay] {
          loggedDrills(daySessions, date: selectedDay, calendar: calendar)
        }
        sessionHero
        weeklyOverview
        objectivePicker
        planBreakdown
        combineLink
      }
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.top, 12)
      .padding(.bottom, 28)
      .frame(maxWidth: 520)
      .frame(maxWidth: .infinity)
    }
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
    .sensoryFeedback(.selection, trigger: selectedDay)
    .sheet(isPresented: $showingPreferences) {
      NavigationStack { WeeklyPreferencesView(store: store) }
    }
    .sheet(item: $choice) { choice in
      let replacing = choice.replacing
      let logged = sessionsByDay[plannedDate] ?? []
      WeeklyDrillPickerView(equipment: preferences?.equipment ?? [],
                            excluding: Set(sessionPlan.map(\.id) + logged.map(\.drillID)),
                            minutes: (preferences?.minutes ?? 0) - duration + (replacing?.minutes ?? 0),
                            selected: replacing) { drill in
        if let replacing { replace(replacing, with: drill) }
        else { append(drill) }
      }
    }
    .alert("Couldn’t save weekly plan", isPresented: $showingError) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(errorMessage)
    }
  }

  private var weeklyOverview: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text("Adaptive weekly plan")
            .font(.title3.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
          Text(preferences.map { "\($0.weekdays.count) \($0.weekdays.count == 1 ? "day" : "days") · \($0.minutes) min · \($0.intensity.title.lowercased())" }
               ?? "Choose days, time and equipment that fit your week.")
            .font(.subheadline)
            .foregroundStyle(AeroTheme.muted)
        }
        Spacer(minLength: 8)
        Button { showingPreferences = true } label: {
          Label(preferences == nil ? "Set up" : "Edit", systemImage: "slider.horizontal.3")
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(AeroTheme.accent)
        .accessibilityHint("Choose training days, session length, intensity and available equipment.")
      }
      NavigationLink {
        PlayerDNAView(store: store)
      } label: {
        Label(profile.aspiration.map { "Goal: \($0.title)" } ?? "Set a playing-style goal",
              systemImage: "arrow.up.right")
          .font(.subheadline.weight(.semibold))
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      }
      .disabled(inProgress)
    }
    .aeroCard()
  }

  private var combineLink: some View {
    NavigationLink {
      CombineView(store: store) { run in start(run) }
    } label: {
      HStack(spacing: 12) {
        Image(systemName: "figure.run")
          .font(.title3)
          .foregroundStyle(AeroTheme.accent)
          .frame(width: 44, height: 44)
          .background(AeroTheme.actionFill.opacity(0.18), in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text("Training Combine").font(.headline).foregroundStyle(AeroTheme.text)
          Text("Test all six skills and compare past results.")
            .font(.footnote).foregroundStyle(AeroTheme.muted)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(AeroTheme.muted)
          .accessibilityHidden(true)
      }
      .aeroCard()
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(inProgress)
    .accessibilityHint(inProgress ? "Finish or resume your active session before opening the Combine." : "")
  }

  @discardableResult
  private func savePlan(_ drills: [DrillID], moving drill: DrillID? = nil, to destination: Date? = nil) -> Bool {
    guard var prefs = preferences else { return false }
    let source = plannedDate
    prefs.overrides.removeAll { $0.date < calendar.startOfDay(for: .now) }
    if let drill, let destination {
      var destinationPlan = planForDay(destination).map(\.id)
      if !destinationPlan.contains(drill) { destinationPlan.append(drill) }
      guard destinationPlan.reduce(0, { $0 + $1.minutes }) <= prefs.minutes else {
        errorMessage = "That session is full. Choose another day or increase session time."
        showingError = true
        return false
      }
      prefs.setPlan(destinationPlan, for: destination, calendar: calendar)
    }
    if let destination, drill == nil {
      let current = planForDay(destination).map(\.id)
      let merged = current + drills.filter { !current.contains($0) }
      guard merged.reduce(0, { $0 + $1.minutes }) <= prefs.minutes else {
        errorMessage = "Today’s session is full. Move individual drills or choose another day."
        showingError = true
        return false
      }
      prefs.setPlan(merged, for: destination, calendar: calendar)
      prefs.setPlan([], for: source, calendar: calendar)
    } else {
      prefs.setPlan(drills, for: source, calendar: calendar)
    }
    var updated = profile
    updated.weekly = prefs
    do {
      try store.saveProfile(updated)
      selectedDay = destination ?? source
      return true
    } catch {
      errorMessage = error.localizedDescription
      showingError = true
      return false
    }
  }

  private func replace(_ drill: DrillID, with replacement: DrillID) {
    var ids = sessionPlan.map(\.id)
    guard let index = ids.firstIndex(of: drill), !ids.contains(replacement) else { return }
    ids[index] = replacement
    let limit = preferences?.minutes ?? Int.max
    guard ids.reduce(0, { $0 + $1.minutes }) <= limit else { return }
    savePlan(ids)
  }

  private func move(_ drill: DrillID, by offset: Int) {
    var ids = sessionPlan.map(\.id)
    guard let index = ids.firstIndex(of: drill), ids.indices.contains(index + offset) else { return }
    ids.swapAt(index, index + offset)
    savePlan(ids)
  }

  private func skip(_ drill: DrillID) {
    savePlan(sessionPlan.map(\.id).filter { $0 != drill })
  }

  private func append(_ drill: DrillID) {
    guard !sessionPlan.contains(where: { $0.id == drill }) else { return }
    let ids = sessionPlan.map(\.id) + [drill]
    let prefs = preferences ?? WeeklyPreferences()
    guard ids.reduce(0, { $0 + $1.minutes }) <= prefs.minutes else { return }
    savePlan(ids)
  }

  private func trainingWeek(calendar: Calendar, sessionsByDay: [Date: [DrillSession]]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Your week")
          .font(.title3.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        Spacer()
        if preferences != nil {
          Button(showHistory ? "Upcoming" : "Past 7 days") {
            selectedDay = nil
            showHistory.toggle()
          }
          .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        } else {
          Text("PAST 7 DAYS").font(.caption2.bold()).foregroundStyle(AeroTheme.muted)
        }
      }
      HStack(spacing: 4) {
        ForEach(days, id: \.self) { day in
          let trained = sessionsByDay[day] != nil
          let scheduled = preferences?.override(for: day, calendar: calendar).map { !$0.isEmpty }
            ?? (preferences?.weekdays.contains(calendar.component(.weekday, from: day)) == true)
          let today = calendar.isDateInToday(day)
          let highlighted = showHistory || preferences == nil ? selectedDay == day : plannedDate == day
          Button {
            selectedDay = selectedDay == day ? nil : day
          } label: {
            VStack(spacing: 6) {
              Text(day, format: Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.narrow))
                .font(.caption.weight(.medium))
                .foregroundStyle(AeroTheme.muted)
              Text(day, format: Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day())
                .font(.subheadline.weight(today ? .bold : .medium).monospacedDigit())
                .foregroundStyle(AeroTheme.text)
              Image(systemName: trained ? "checkmark.circle.fill" : scheduled ? "circle.fill" : "circle")
                .font(.caption)
                .foregroundStyle(trained ? AeroTheme.accent : scheduled ? AeroTheme.actionFill : AeroTheme.border)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(highlighted ? AeroTheme.actionFill.opacity(0.28) : today ? AeroTheme.actionFill.opacity(0.14) : .clear, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
          }
          .buttonStyle(.plain)
          .disabled(showHistory || preferences == nil ? !trained : inProgress)
          .accessibilityLabel(day.formatted(date: .complete, time: .omitted)
                              + (trained ? ", trained" : scheduled ? ", planned training day" : ", no training logged"))
          .accessibilityAddTraits(highlighted ? .isSelected : [])
        }
      }
      .padding(8)
      .background(AeroTheme.surface, in: .rect(cornerRadius: AeroTheme.cardRadius))
      if let selectedDay, let daySessions = sessionsByDay[selectedDay] {
        Text("Training logged · \(daySessions.count) \(daySessions.count == 1 ? "drill" : "drills")")
          .font(.caption.weight(.medium))
          .foregroundStyle(AeroTheme.muted)
          .accessibilityAddTraits(.updatesFrequently)
      }
    }
  }

  private var sessionHero: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 8) {
          Text(inProgress ? "SESSION IN PROGRESS" : calendar.isDateInToday(plannedDate) ? "AERO TRAINING · TODAY" : plannedDate.formatted(.dateTime.weekday(.wide).month().day()).uppercased())
            .font(.caption.weight(.bold))
            .tracking(1.1)
            .foregroundStyle(AeroTheme.ink.opacity(0.72))
          Text(sessionTitle)
            .font(AeroTheme.display(.title2))
            .foregroundStyle(AeroTheme.ink)
            .fixedSize(horizontal: false, vertical: true)
          Text(recommendation)
            .font(.subheadline)
            .foregroundStyle(AeroTheme.ink.opacity(0.78))
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 2)
        PitchArtwork()
          .frame(width: 72, height: 86)
          .accessibilityHidden(true)
      }
      let drills = sessionPlan
      if !drills.isEmpty || inProgress {
        HStack(spacing: 18) {
          Label(drills.count == 1 ? "1 drill" : "\(drills.count) drills", systemImage: "figure.soccer")
          Label("About \(duration) min", systemImage: "clock")
        }
        .font(.subheadline.weight(.semibold).monospacedDigit())
        .foregroundStyle(AeroTheme.ink)
        Button {
          if !inProgress, preferences != nil {
            let today = calendar.startOfDay(for: .now)
            guard savePlan(drills.map(\.id), to: plannedDate == today ? nil : today) else { return }
          }
          start(TrainingRun(plan: drills))
        } label: {
          let resume = completed.count >= drills.count ? "View Results" : "Resume Session"
          let startTitle = calendar.isDateInToday(plannedDate) ? "Start Session" : "Train today instead"
          Label(inProgress ? resume : startTitle, systemImage: "arrow.right")
        }
        .buttonStyle(AeroButtonStyle())
      }
    }
    .padding(AeroTheme.cardInset)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      RoundedRectangle(cornerRadius: AeroTheme.cardRadius)
        .fill(LinearGradient(colors: [Color(red: 1, green: 0.82, blue: 0.68), Color(red: 1, green: 0.66, blue: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
  }

  private var objectivePicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Training focus")
        .font(.title3.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      Picker("Training objective", selection: $objective) {
        ForEach(TrainingObjective.allCases) { choice in
          Text(choice.title).tag(choice)
        }
      }
      .pickerStyle(.menu)
      .tint(AeroTheme.accent)
      .disabled(inProgress)
      .frame(minHeight: 44, alignment: .leading)
      if inProgress {
        Text("Focus stays fixed while this session is in progress.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }
    }
    .aeroCard()
    .sensoryFeedback(.selection, trigger: objective)
  }

  private var planBreakdown: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Session plan")
          .font(.title3.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        Spacer()
        Text("IN ORDER")
          .font(.caption2.weight(.bold))
          .tracking(1)
          .foregroundStyle(AeroTheme.muted)
      }
      if sessionPlan.isEmpty {
        Text("No drills are available for this focus yet.")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
      } else {
        ForEach(Array(sessionPlan.enumerated()), id: \.element.id) { index, item in
          if index > 0 { Divider() }
          HStack {
            drillRow(item, number: index + 1, index: index)
            if preferences != nil && !inProgress {
              Menu {
                Button("Replace drill", systemImage: "arrow.triangle.2.circlepath") {
                  choice = DrillChoice(replacing: item.id)
                }
                Menu("Reschedule", systemImage: "calendar") {
                  ForEach((1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: plannedDate) }, id: \.self) { day in
                    Button(day.formatted(.dateTime.weekday(.wide).month().day())) {
                      savePlan(sessionPlan.map(\.id).filter { $0 != item.id }, moving: item.id, to: day)
                    }
                  }
                }
                Button("Move earlier", systemImage: "arrow.up") { move(item.id, by: -1) }.disabled(index == 0)
                Button("Move later", systemImage: "arrow.down") { move(item.id, by: 1) }.disabled(index == sessionPlan.count - 1)
                Button("Skip drill", systemImage: "minus.circle", role: .destructive) { skip(item.id) }
              } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
              }
              .accessibilityLabel("Edit \(DashboardCatalog.byID[item.id]?.title ?? item.attribute.title)")
            }
          }
        }
      }
      if preferences != nil {
        Button { choice = DrillChoice(replacing: nil) } label: {
          Label("Add drill", systemImage: "plus.circle")
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .disabled(inProgress)
      }
    }
    .aeroCard()
  }

  private func drillRow(_ item: RecommendedDrill, number: Int, index: Int) -> some View {
    NavigationLink(value: item.id) {
      HStack(alignment: .top, spacing: 12) {
        Group {
          if completed.contains(item.id) {
            Image(systemName: "checkmark").accessibilityLabel("Completed")
          } else {
            Text(number, format: .number)
          }
        }
        .font(.caption.weight(.bold).monospacedDigit())
        .foregroundStyle(AeroTheme.text)
        .frame(width: 26, height: 26)
        .background(item.attribute.tint.opacity(0.20), in: Circle())
        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(DashboardCatalog.byID[item.id]?.title ?? item.attribute.title)
              .font(.headline)
              .foregroundStyle(AeroTheme.text)
            Spacer(minLength: 0)
            Text("\(item.id.minutes) min")
              .font(.caption.weight(.semibold).monospacedDigit())
              .foregroundStyle(AeroTheme.muted)
          }
          Text(completed.contains(item.id) ? "Result saved" : item.reason)
            .font(.subheadline)
            .foregroundStyle(AeroTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(AeroTheme.muted)
          .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
  }

  private func loggedDrills(_ daySessions: [DrillSession], date: Date, calendar: Calendar) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).month(.wide).day()))
        .font(.title3.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      ForEach(daySessions.sorted { $0.performedAt < $1.performedAt }) { session in
        NavigationLink(value: session.drillID) {
          HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
              .foregroundStyle(AeroTheme.accent)
              .accessibilityHidden(true)
            Text(DashboardCatalog.byID[session.drillID]?.title ?? session.drillID.rawValue)
              .font(.subheadline.weight(.medium))
              .foregroundStyle(AeroTheme.text)
            Spacer()
            Text(session.performedAt, format: Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).hour().minute())
              .font(.caption.monospacedDigit())
              .foregroundStyle(AeroTheme.muted)
          }
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
      }
    }
    .aeroCard()
  }

  private var sessionTitle: String {
    if sessionPlan.isEmpty { return "Rest day" }
    if let target { return "\(target.title) session" }
    return switch objective {
    case .current: "All-round session"
    case .best: "Discovery session"
    case .balanced: "Balanced session"
    }
  }

  private var recommendation: String {
    if sessionPlan.isEmpty { return "No drills left for this day. Choose another date to preview your next session." }
    if rating.rankings.isEmpty {
      return "Start with untested skills. Complete all 11 drills to compare positions."
    }
    if let first = sessionPlan.first, let target {
      if first.goal == nil { return "Maintain your strongest results for \(target.title.lowercased())." }
      return "Start with \(first.attribute.title) to work on your \(target.rawValue) rating."
    }
    return objective == .current
      ? "Choose an outfield position in Settings to focus your training. For now, start with your weakest skills."
      : "Bring your lowest measured skills closer together."
  }

}

private struct PitchArtwork: View {
  var body: some View {
    Canvas { context, size in
      let field = CGRect(x: 5, y: 5, width: size.width - 10, height: size.height - 10)
      var pitch = Path()
      pitch.addRoundedRect(in: field, cornerSize: CGSize(width: 12, height: 12))
      pitch.move(to: CGPoint(x: field.midX, y: field.minY))
      pitch.addLine(to: CGPoint(x: field.midX, y: field.maxY))
      pitch.addEllipse(in: CGRect(x: field.midX - 13, y: field.midY - 13, width: 26, height: 26))
      pitch.addRect(CGRect(x: field.midX - 19, y: field.minY, width: 38, height: 14))
      pitch.addRect(CGRect(x: field.midX - 19, y: field.maxY - 14, width: 38, height: 14))
      context.stroke(pitch, with: .color(AeroTheme.ink.opacity(0.45)), lineWidth: 1.2)
      for point in [CGPoint(x: field.midX, y: field.minY + 22), CGPoint(x: field.midX - 17, y: field.midY + 19), CGPoint(x: field.midX + 15, y: field.maxY - 22)] {
        let mark = CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)
        context.fill(Path(ellipseIn: mark), with: .color(AeroTheme.ink.opacity(0.78)))
      }
      var run = Path()
      run.move(to: CGPoint(x: field.midX, y: field.minY + 22))
      run.addLine(to: CGPoint(x: field.midX - 17, y: field.midY + 19))
      run.addLine(to: CGPoint(x: field.midX + 15, y: field.maxY - 22))
      context.stroke(run, with: .color(AeroTheme.ink.opacity(0.62)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [3, 3]))
    }
  }
}
