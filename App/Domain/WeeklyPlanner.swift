import Foundation

enum TrainingEquipment: String, CaseIterable, Identifiable, Codable, Sendable {
  case ball, wall, markers, cones, stopwatch, timingSystem, partner, goal, route

  var id: Self { self }

  var title: String {
    switch self {
    case .ball: "Soccer ball"
    case .wall: "Wall"
    case .markers: "Markers or tape"
    case .cones: "Six cones"
    case .stopwatch: "Stopwatch"
    case .timingSystem: "Electronic timing"
    case .partner: "Training partner"
    case .goal: "Goal"
    case .route: "Measured route"
    }
  }
}

enum TrainingIntensity: String, CaseIterable, Identifiable, Codable, Sendable {
  case recovery, balanced, building

  var id: Self { self }

  var title: String {
    switch self {
    case .recovery: "Recovery"
    case .balanced: "Balanced"
    case .building: "Building"
    }
  }

  var detail: String {
    switch self {
    case .recovery: "Keep sessions light and leave room to recover."
    case .balanced: "Build a steady, repeatable routine."
    case .building: "Use your available time for more practice."
    }
  }

  fileprivate var volume: Double {
    switch self {
    case .recovery: 0.65
    case .balanced: 1
    case .building: 1
    }
  }
}

struct WeeklyPlanOverride: Codable, Equatable, Sendable {
  var date: Date
  var drills: [DrillID]
}

struct WeeklyPreferences: Codable, Equatable, Sendable {
  var weekdays: Set<Int>
  var minutes: Int
  var equipment: Set<TrainingEquipment>
  var intensity: TrainingIntensity
  var overrides: [WeeklyPlanOverride]
  var startedAt: Date

  init(weekdays: Set<Int> = [2, 4, 6], minutes: Int = 30,
       equipment: Set<TrainingEquipment> = [.ball, .wall, .markers], intensity: TrainingIntensity = .balanced,
       overrides: [WeeklyPlanOverride] = [], startedAt: Date = .now) {
    self.weekdays = weekdays
    self.minutes = minutes
    self.equipment = equipment
    self.intensity = intensity
    self.overrides = overrides
    self.startedAt = startedAt
  }

  var isValid: Bool {
    !weekdays.isEmpty && weekdays.allSatisfy { (1...7).contains($0) }
      && (15...120).contains(minutes)
      && startedAt.timeIntervalSinceReferenceDate.isFinite
      && Set(overrides.map(\.date)).count == overrides.count
      && overrides.allSatisfy { override in
        override.date.timeIntervalSinceReferenceDate.isFinite
          && Set(override.drills).count == override.drills.count
      }
  }

  func override(for date: Date, calendar: Calendar) -> [DrillID]? {
    overrides.first { calendar.isDate($0.date, inSameDayAs: date) }?.drills
  }

  mutating func setPlan(_ drills: [DrillID], for date: Date, calendar: Calendar) {
    guard date.timeIntervalSinceReferenceDate.isFinite, Set(drills).count == drills.count else { return }
    let day = calendar.startOfDay(for: date)
    if let index = overrides.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: day) }) {
      overrides[index].drills = drills
    } else {
      overrides.append(WeeklyPlanOverride(date: day, drills: drills))
    }
  }


}

extension DrillID {
  var minutes: Int {
    switch self {
    case .sprint10: 8
    case .sprint20: 10
    case .juggling: 5
    case .coneSlalom: 12
    case .firstTouch: 10
    case .longPass: 12
    case .mile: 15
    case .wallPassing: 5
    case .targetShooting: 12
    case .weakFootSlalom: 10
    case .weakFootWallPassing: 5
    }
  }

  func isAvailable(with equipment: Set<TrainingEquipment>) -> Bool {
    func has(_ item: TrainingEquipment) -> Bool { equipment.contains(item) }
    return switch self {
    case .sprint10, .sprint20:
      has(.cones) && (has(.stopwatch) || has(.timingSystem))
    case .juggling:
      has(.ball)
    case .coneSlalom, .weakFootSlalom:
      has(.ball) && has(.cones) && has(.stopwatch)
    case .firstTouch:
      has(.ball) && has(.cones) && has(.partner)
    case .longPass:
      has(.ball) && (has(.markers) || has(.cones))
    case .mile:
      has(.route) && has(.stopwatch)
    case .wallPassing, .weakFootWallPassing:
      has(.ball) && has(.wall) && (has(.markers) || has(.cones))
    case .targetShooting:
      has(.ball) && has(.goal) && (has(.markers) || has(.cones))
    }
  }
}

enum WeeklyPlanner {
  static func recommended(profile: PlayerProfile, rating: AeroRating, sessions: [DrillSession],
                          objective: TrainingObjective, date: Date, calendar: Calendar,
                          on selected: Date? = nil) -> [RecommendedDrill] {
    guard let prefs = profile.weekly, prefs.isValid,
          let day = selected ?? scheduledDate(preferences: prefs, from: date, calendar: calendar) else {
      return TrainingRecommendationEngine.plan(for: rating, target: objective.target(for: rating),
                                                aspiration: profile.aspiration)
    }
    let requested = prefs.override(for: day, calendar: calendar)
    guard requested != nil || prefs.weekdays.contains(calendar.component(.weekday, from: day)) else { return [] }
    let today = calendar.startOfDay(for: date)
    let first = calendar.startOfDay(for: prefs.startedAt)
    let recent = calendar.date(byAdding: .day, value: -7, to: today) ?? today
    var trained: Set<Date> = []
    var done: Set<DrillID> = []
    for result in sessions where result.performedAt >= recent && result.performedAt <= date
      && result.protocolVersion == RatingConfiguration.observed.protocolVersion {
      let logged = calendar.startOfDay(for: result.performedAt)
      trained.insert(logged)
      if logged == day { done.insert(result.drillID) }
    }
    let style = profile.aspiration ?? PlayerDNA.matches(for: rating).first?.style
    let candidates = TrainingRecommendationEngine.plan(
      for: rating, target: objective.target(for: rating), limit: DrillID.allCases.count, aspiration: style
    ).filter { $0.id.isAvailable(with: prefs.equipment) }
    if let requested {
      // Manual changes fix the selection, not the rating or its suggested targets.
      var remaining = max(0, prefs.minutes - done.reduce(0) { $0 + $1.minutes })
      return requested.compactMap { id in
        guard !done.contains(id), id.minutes <= remaining,
              let candidate = candidates.first(where: { $0.id == id }) else { return nil }
        remaining -= id.minutes
        return candidate
      }
    }
    var misses = 0
    for offset in 1...7 {
      guard let past = calendar.date(byAdding: .day, value: -offset, to: today), past >= first,
            prefs.weekdays.contains(calendar.component(.weekday, from: past)), !trained.contains(past),
            prefs.override(for: past, calendar: calendar) != [] else { continue }
      misses += 1
    }
    let consecutive = calendar.date(byAdding: .day, value: -1, to: day).map { prior in
      trained.contains(prior) || (prior >= today && prefs.weekdays.contains(calendar.component(.weekday, from: prior)))
    } ?? false
    let budget = max(5, Int(Double(prefs.minutes) * prefs.intensity.volume) - 5 * (misses + (consecutive ? 1 : 0)))
    var remaining = budget - done.reduce(0) { $0 + $1.minutes }
    var ordered = candidates
    let firstDay = scheduledDate(preferences: prefs, from: first, calendar: calendar)
    if day == firstDay && profile.aspiration == nil && rating.records.isEmpty
        && PracticeGoal.starterDrills.allSatisfy({ $0.isAvailable(with: prefs.equipment) }) {
      ordered = PracticeGoal.starterDrills.compactMap { id in candidates.first { $0.id == id } }
    } else if !candidates.isEmpty {
      // Rotate through the highest-priority drills across the week, without replaying past weeks.
      let weekday = calendar.component(.weekday, from: day)
      let preceding = (0..<7).prefix { (calendar.firstWeekday - 1 + $0) % 7 + 1 != weekday }
      let rotation = preceding.filter { prefs.weekdays.contains((calendar.firstWeekday - 1 + $0) % 7 + 1) }.count
      let offset = rotation % min(4, candidates.count)
      ordered = Array(candidates.dropFirst(offset)) + Array(candidates.prefix(offset))
    }
    var result: [RecommendedDrill] = []
    for item in ordered where !done.contains(item.id) && item.id.minutes <= remaining {
      if consecutive && (item.attribute == .speed || item.attribute == .physical) { continue }
      result.append(item)
      remaining -= item.id.minutes
    }
    return result
  }

  static func scheduledDate(preferences: WeeklyPreferences, from date: Date, calendar: Calendar) -> Date? {
    guard preferences.isValid else { return nil }
    let today = calendar.startOfDay(for: date)
    for offset in 0..<7 {
      guard let candidate = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
      if let edited = preferences.override(for: candidate, calendar: calendar) {
        if !edited.isEmpty { return candidate }
      } else if preferences.weekdays.contains(calendar.component(.weekday, from: candidate)) {
        return candidate
      }
    }
    return today
  }
}
