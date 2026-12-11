import Foundation

struct TrainingActivity {
  struct Week: Identifiable {
    let start: Date
    let sessionCount: Int

    var id: Date { start }
  }

  let streak: Int
  let trainingDays: Int
  let lastTrained: Date?
  let monthlyDrillCount: Int
  let monthlySessionCount: Int
  let weeks: [Week]

  private let histories: [DrillID: [TimingMethod?: [DrillSession]]]

  init(sessions: [DrillSession], now: Date, calendar: Calendar, catalog: [DrillID: DrillDefinition]) {
    let today = calendar.startOfDay(for: now)
    let monthStart = calendar.dateInterval(of: .month, for: now)?.start
    var weekStarts: [Date] = []
    var instant = now
    for _ in 0..<6 {
      guard let start = calendar.dateInterval(of: .weekOfYear, for: instant)?.start else { break }
      weekStarts.append(start)
      instant = start.addingTimeInterval(-1)
    }
    let earliestWeek = weekStarts.last

    var days: Set<Date> = []
    var latest: Date?
    var monthlyDrills: Set<DrillID> = []
    var monthlySessions = 0
    var sessionsByWeek: [Date: Int] = [:]
    var histories: [DrillID: [TimingMethod?: [DrillSession]]] = [:]
    for session in sessions where session.performedAt <= now && Self.isValid(session, in: catalog) {
      let date = session.performedAt
      days.insert(calendar.startOfDay(for: date))
      if latest.map({ date > $0 }) ?? true { latest = date }
      if let monthStart, date >= monthStart {
        monthlyDrills.insert(session.drillID)
        monthlySessions += 1
      }
      if let earliestWeek, date >= earliestWeek,
         let week = calendar.dateInterval(of: .weekOfYear, for: date)?.start {
        sessionsByWeek[week, default: 0] += 1
      }
      histories[session.drillID, default: [:]][session.timingMethod, default: []].append(session)
    }

    // An instant just before local midnight belongs to the previous civil day, even across DST.
    var day = days.contains(today) ? today : calendar.startOfDay(for: today.addingTimeInterval(-1))
    var streak = 0
    while days.contains(day) {
      streak += 1
      day = calendar.startOfDay(for: day.addingTimeInterval(-1))
    }

    self.streak = streak
    trainingDays = days.count
    lastTrained = latest
    monthlyDrillCount = monthlyDrills.count
    monthlySessionCount = monthlySessions
    weeks = weekStarts.reversed().map { Week(start: $0, sessionCount: sessionsByWeek[$0, default: 0]) }
    self.histories = histories
  }

  static func coveredDrills(in sessions: [DrillSession], asOf now: Date,
                            catalog: [DrillID: DrillDefinition]) -> Set<DrillID> {
    var drills: Set<DrillID> = []
    for session in sessions where session.performedAt <= now && !drills.contains(session.drillID) {
      if isValid(session, in: catalog) { drills.insert(session.drillID) }
    }
    return drills
  }

  func hasResults(for drill: DrillID) -> Bool {
    histories[drill] != nil
  }

  func sessions(for drill: DrillID, timingMethod: TimingMethod? = nil) -> [DrillSession] {
    histories[drill]?[timingMethod] ?? []
  }

  private static func isValid(_ session: DrillSession, in catalog: [DrillID: DrillDefinition]) -> Bool {
    guard let drill = catalog[session.drillID] else { return false }
    return (try? session.validate(against: drill)) != nil
  }
}
