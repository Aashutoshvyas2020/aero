import Foundation

@main
struct WeeklyPlannerChecks {
  static func main() throws {
    checkDurationsAndEquipment()
    try checkScheduleAndEdits()
    try checkAdaptation()
    print("Weekly planner checks passed.")
  }

  private static func checkDurationsAndEquipment() {
    precondition(PracticeGoal.starterDrills.reduce(0) { $0 + $1.minutes } == 15)
    let solo = WeeklyPreferences().equipment
    precondition(DrillID.juggling.isAvailable(with: solo)
                 && DrillID.wallPassing.isAvailable(with: solo)
                 && DrillID.weakFootWallPassing.isAvailable(with: solo),
                 "Default solo gear supports ball and wall drills")
    precondition(!DrillID.coneSlalom.isAvailable(with: solo)
                 && !DrillID.firstTouch.isAvailable(with: solo)
                 && !DrillID.targetShooting.isAvailable(with: solo),
                 "Unavailable cones, partner and goal must not be assumed")
    precondition(DrillID.wallPassing.isAvailable(with: [.ball, .wall, .cones])
                 && DrillID.sprint10.isAvailable(with: [.cones, .stopwatch])
                 && DrillID.sprint10.isAvailable(with: [.cones, .timingSystem]),
                 "Alternative markers and timing methods unlock compatible drills")
  }

  private static func checkScheduleAndEdits() throws {
    let calendar = utcCalendar()
    let monday = date("2026-12-14T12:00:00Z")
    let preferences = WeeklyPreferences(weekdays: [4], minutes: 45)
    let next = WeeklyPlanner.scheduledDate(preferences: preferences, from: monday, calendar: calendar)
    precondition(next.map { calendar.component(.weekday, from: $0) } == 4
                 && next.map { calendar.component(.day, from: $0) } == 16,
                 "Planner chooses next enabled calendar weekday")

    var edited = WeeklyPreferences(startedAt: monday)
    edited.setPlan([.weakFootWallPassing, .juggling], for: monday, calendar: calendar)
    precondition(edited.override(for: monday, calendar: calendar) == [.weakFootWallPassing, .juggling],
                 "Edits preserve drill order")
    let nextMonday = calendar.date(byAdding: .day, value: 7, to: monday)!
    precondition(edited.override(for: nextMonday, calendar: calendar) == nil,
                 "A skipped or edited plan does not affect later weeks")
    edited.setPlan([], for: monday, calendar: calendar)
    precondition(edited.override(for: monday, calendar: calendar) == [],
                 "An empty override preserves an intentional skipped session")
    let roundTrip = try JSONDecoder().decode(WeeklyPreferences.self, from: JSONEncoder().encode(edited))
    precondition(roundTrip == edited && roundTrip.isValid, "Weekly edits persist through profile encoding")
    precondition(!WeeklyPreferences(weekdays: [], minutes: 30).isValid
                 && !WeeklyPreferences(weekdays: [2], minutes: 121).isValid,
                 "Invalid schedules and time budgets cannot be saved")
  }

  private static func checkAdaptation() throws {
    let calendar = utcCalendar()
    let monday = date("2026-12-14T12:00:00Z")
    var profile = PlayerProfile(name: "Test player", birthMonth: 5, birthYear: 2010, position: .centralMidfielder)
    profile.weekly = WeeklyPreferences(weekdays: [2], minutes: 30, intensity: .building, startedAt: monday)
    let rating = AeroRating(profile: profile, sessions: [], asOf: monday)
    let defaultPlan = WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: [], objective: .current,
                                                date: monday, calendar: calendar)
    precondition(defaultPlan.map(\.id) == [.juggling, .wallPassing, .weakFootWallPassing],
                 "First workout fits three short solo-friendly drills inside 30 minutes")
    precondition(defaultPlan.reduce(0) { $0 + $1.id.minutes } == 15,
                 "Starter drills match the onboarding time estimate")

    var shortened = WeeklyPreferences(weekdays: [2], minutes: 15, equipment: Set(TrainingEquipment.allCases),
                                      startedAt: monday)
    shortened.setPlan([.mile, .juggling], for: monday, calendar: calendar)
    var budgetProfile = profile
    budgetProfile.weekly = shortened
    let withinBudget = WeeklyPlanner.recommended(profile: budgetProfile, rating: rating, sessions: [], objective: .current,
                                                 date: monday, calendar: calendar, on: monday)
    precondition(withinBudget.map(\.id) == [.mile],
                 "Saved overrides stay within session length after preferences change")

    let lastMonday = try session(.juggling, at: "2026-12-07T10:00:00Z")
    let notMissed = WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: [lastMonday],
                                              objective: .current, date: monday, calendar: calendar)
    precondition(notMissed.map(\.id) == defaultPlan.map(\.id), "Practice before scheduling does not count as a missed day")

    let partial = try session(.juggling, at: "2026-12-14T09:00:00Z")
    let remaining = WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: [partial],
                                              objective: .current, date: monday, calendar: calendar)
    precondition(remaining.map(\.id) == [.wallPassing, .weakFootWallPassing],
                 "One logged result completes only that drill, not the entire workout")
    let restOfWorkout = try [
      session(.juggling, at: "2026-12-14T09:00:00Z"),
      session(.wallPassing, at: "2026-12-14T09:05:00Z"),
      session(.weakFootWallPassing, at: "2026-12-14T09:10:00Z"),
    ]
    precondition(WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: restOfWorkout,
                                           objective: .current, date: monday, calendar: calendar).isEmpty,
                 "Completing all starter drills does not refill the workout")

    profile.weekly = WeeklyPreferences(weekdays: [1, 2, 3], minutes: 15, intensity: .balanced,
                                       startedAt: date("2026-12-07T10:00:00Z"))
    let wednesday = date("2026-12-16T12:00:00Z")
    let missed = WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: [],
                                           objective: .current, date: wednesday, calendar: calendar)
    precondition(missed.count == 1, "Only missed scheduled days after setup reduce session volume")
    let friday = calendar.date(byAdding: .day, value: 4, to: calendar.startOfDay(for: monday))!
    profile.weekly?.setPlan([.wallPassing], for: friday, calendar: calendar)
    let moved = WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: [], objective: .current,
                                          date: monday, calendar: calendar, on: friday)
    precondition(moved.map(\.id) == [.wallPassing], "Rescheduling to a rest day must preserve exactly that drill")
    profile.weekly?.setPlan([.weakFootWallPassing], for: monday, calendar: calendar)
    let substituted = WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: [], objective: .current,
                                                date: monday, calendar: calendar)
    precondition(substituted.map(\.id) == [.weakFootWallPassing])
    profile.weekly?.setPlan([], for: monday, calendar: calendar)
    let skipped = WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: [], objective: .current,
                                           date: monday, calendar: calendar, on: calendar.startOfDay(for: monday))
    precondition(skipped.isEmpty, "Skipping the last drill keeps the selected day empty")

    profile.weekly = WeeklyPreferences(weekdays: [2, 4, 6], minutes: 30, intensity: .building, startedAt: monday)
    let firstDaySessions = try [
      session(.juggling, at: "2026-12-14T09:00:00Z"),
      session(.wallPassing, at: "2026-12-14T09:05:00Z"),
      session(.weakFootWallPassing, at: "2026-12-14T09:10:00Z"),
    ]
    let secondDay = date("2026-12-16T12:00:00Z")
    let secondPlan = WeeklyPlanner.recommended(profile: profile, rating: rating, sessions: firstDaySessions,
                                               objective: .current, date: secondDay, calendar: calendar)
    precondition(secondPlan.map(\.id) != defaultPlan.map(\.id),
                 "Plan rotates across training days instead of repeating one fixed list")
  }

  private static func session(_ id: DrillID, at timestamp: String) throws -> DrillSession {
    try DrillSession(drill: definition(id), performedAt: date(timestamp), input: input(for: id))
  }

  private static func input(for id: DrillID) -> DrillInput {
    switch id {
    case .juggling: .juggling(touches: 12)
    case .wallPassing, .weakFootWallPassing: .hits(count: 12)
    default: .juggling(touches: 12)
    }
  }

  private static func definition(_ id: DrillID) -> DrillDefinition {
    let attribute: Attribute = switch id {
    case .wallPassing: .passing
    case .weakFootWallPassing: .weakFoot
    default: .ballControl
    }
    let lowerIsBetter = id == .sprint10 || id == .sprint20 || id == .coneSlalom || id == .weakFootSlalom || id == .mile
    return DrillDefinition(id: id, title: "Test", attribute: attribute, equipment: "", instructions: "", unit: "",
                           protocolVersion: 1, lowerIsBetter: lowerIsBetter)
  }

  private static func date(_ value: String) -> Date {
    ISO8601DateFormatter().date(from: value)!
  }

  private static func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    calendar.firstWeekday = 2
    return calendar
  }
}
