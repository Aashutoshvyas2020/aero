import Foundation

struct PracticeGoal {
  let current: Set<Int>
  let weekdays: Set<Int>

  init(current: Set<Int>, daysPerWeek: Int, firstWeekday: Int) {
    self.current = current
    // Keep existing days first, then fill the longest breaks between sessions.
    let week = (0..<7).map { (firstWeekday - 1 + $0) % 7 + 1 }
    var order = week.filter(current.contains)
    while order.count < daysPerWeek {
      func spacing(_ day: Int) -> Int {
        order.map { min(abs(day - $0), 7 - abs(day - $0)) }.min() ?? 7
      }
      guard let next = week.filter({ !order.contains($0) }).max(by: { spacing($0) < spacing($1) }) else { break }
      order.append(next)
    }
    weekdays = Set(order.prefix(daysPerWeek))
  }

  var sessions: Int { weekdays.count * 52 }
  var difference: Int { sessions - current.count * 52 }

  var preferences: WeeklyPreferences {
    var preferences = WeeklyPreferences()
    preferences.weekdays = weekdays
    return preferences
  }

  static let starterDrills: [DrillID] = [.juggling, .wallPassing, .weakFootWallPassing]

  static func firstSession(for profile: PlayerProfile, date: Date) -> TrainingRun {
    let rating = AeroRating(profile: profile, sessions: [], asOf: date)
    let catalog = TrainingRecommendationEngine.plan(for: rating, target: rating.preferred, limit: DrillID.allCases.count)
    return TrainingRun(plan: starterDrills.compactMap { id in catalog.first { $0.id == id } })
  }
}
