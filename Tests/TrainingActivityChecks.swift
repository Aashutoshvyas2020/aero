import Foundation

@main
struct TrainingActivityChecks {
  private let catalog: [DrillID: DrillDefinition]

  static func main() throws {
    let path = CommandLine.arguments.dropFirst().first ?? "App/Resources/Catalog/drills.json"
    let drills = try DrillDefinition.loadCatalog(from: URL(fileURLWithPath: path))
    try Self(catalog: Dictionary(uniqueKeysWithValues: drills.map { ($0.id, $0) })).checkActivity()
    print("Training activity checks passed.")
  }

  private func checkActivity() throws {
    let westCoast = calendar(in: "America/Los_Angeles")
    let utc = calendar(in: "UTC")

    let beforeMidnight = try session(.juggling, at: "2026-02-28T23:59:30-08:00")
    let atMidnight = try session(.juggling, at: "2026-03-01T00:00:00-08:00")
    let repeatDrill = try session(.juggling, at: "2026-03-01T01:00:00-08:00")
    let future = try session(.sprint10, at: "2026-03-01T14:30:00-08:00")
    let now = date("2026-03-01T12:00:00-08:00")
    let sessions = [future, repeatDrill, beforeMidnight, atMidnight]
    let local = TrainingActivity(sessions: sessions, now: now, calendar: westCoast, catalog: catalog)
    precondition(local.trainingDays == 2 && local.streak == 2, "Local midnight splits training days")
    precondition(local.lastTrained == repeatDrill.performedAt, "Future sessions do not move last trained")
    precondition(local.monthlyDrillCount == 1 && local.monthlySessionCount == 2,
                 "Month starts at local midnight and repeated drills count as separate sessions")
    precondition(local.weeks.last?.start == date("2026-02-23T00:00:00-08:00") &&
                 local.weeks.last?.sessionCount == 3, "Calendar weeks can cross month boundaries")
    precondition(TrainingActivity.coveredDrills(in: sessions, asOf: now, catalog: catalog) == [.juggling],
                 "Coverage counts each valid performed drill once")

    let utcActivity = TrainingActivity(sessions: sessions, now: now, calendar: utc, catalog: catalog)
    precondition(utcActivity.trainingDays == 1 && utcActivity.monthlySessionCount == 3,
                 "Same instants group differently in another time zone")

    let spring = try [
      session(.juggling, at: "2026-03-07T23:55:00-08:00"),
      session(.juggling, at: "2026-03-08T00:05:00-08:00"),
      session(.juggling, at: "2026-03-09T00:05:00-07:00"),
    ]
    let afterSpring = TrainingActivity(sessions: spring, now: date("2026-03-09T12:00:00-07:00"),
                                       calendar: westCoast, catalog: catalog)
    precondition(afterSpring.streak == 3 && afterSpring.weeks.suffix(2).map(\.sessionCount) == [2, 1],
                 "Short DST day neither breaks streak nor shifts the Monday boundary")

    let fall = try [
      session(.juggling, at: "2026-10-31T23:55:00-07:00"),
      session(.juggling, at: "2026-11-01T01:30:00-07:00"),
      session(.juggling, at: "2026-11-01T01:30:00-08:00"),
    ]
    let afterFall = TrainingActivity(sessions: fall, now: date("2026-11-02T09:00:00-08:00"),
                                     calendar: westCoast, catalog: catalog)
    precondition(afterFall.streak == 2 && afterFall.trainingDays == 2 && afterFall.monthlySessionCount == 2,
                 "Yesterday keeps a streak alive, and both repeated-hour sessions share a day")
    let missedDay = TrainingActivity(sessions: fall, now: date("2026-11-03T09:00:00-08:00"),
                                     calendar: westCoast, catalog: catalog)
    precondition(missedDay.streak == 0 && missedDay.lastTrained == fall.last?.performedAt,
                 "Missing both today and yesterday ends the streak without erasing activity")

    let hand = try session(.sprint10, at: "2026-03-01T11:00:00-08:00")
    let electronic = try session(.sprint10, at: "2026-03-01T11:15:00-08:00", method: .electronic)
    let otherSprint = try session(.sprint20, at: "2026-03-01T11:30:00-08:00")
    let mixed = TrainingActivity(sessions: sessions + [hand, electronic, otherSprint], now: now,
                                 calendar: westCoast, catalog: catalog)
    precondition(mixed.sessions(for: .sprint10, timingMethod: .handTimed).map(\.id) == [hand.id] &&
                 mixed.sessions(for: .sprint10, timingMethod: .electronic).map(\.id) == [electronic.id] &&
                 mixed.sessions(for: .juggling).count == 3, "Histories do not mix drills or timing methods")

    var stale = try JSONSerialization.jsonObject(with: JSONEncoder().encode(hand)) as! [String: Any]
    stale["protocolVersion"] = hand.protocolVersion + 1
    let staleSession = try JSONDecoder().decode(DrillSession.self, from: JSONSerialization.data(withJSONObject: stale))
    precondition(TrainingActivity.coveredDrills(in: [staleSession], asOf: now, catalog: catalog).isEmpty,
                 "An incompatible protocol cannot contribute to coverage")
  }

  private func session(_ id: DrillID, at timestamp: String, method: TimingMethod = .handTimed) throws -> DrillSession {
    let drill = catalog[id]!
    let input: DrillInput = id == .juggling ? .juggling(touches: 10) : .sprint(times: [4, 5, 6], method: method)
    return try DrillSession(drill: drill, performedAt: date(timestamp), input: input)
  }

  private func date(_ timestamp: String) -> Date {
    ISO8601DateFormatter().date(from: timestamp)!
  }

  private func calendar(in timeZone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZone)!
    calendar.firstWeekday = 2
    return calendar
  }
}
