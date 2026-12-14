import Foundation

enum PlayingPosition: String, CaseIterable, Identifiable, Codable, Sendable {
  case centerBack, leftBack, rightBack, leftWingBack, rightWingBack
  case defensiveMidfielder, centralMidfielder, attackingMidfielder
  case leftMidfielder, rightMidfielder
  case leftWing, rightWing, striker, centerForward, goalkeeper

  var id: String { rawValue }

  var title: String {
    switch self {
    case .centerBack: "Center Back"
    case .leftBack: "Left Back"
    case .rightBack: "Right Back"
    case .leftWingBack: "Left Wing Back"
    case .rightWingBack: "Right Wing Back"
    case .defensiveMidfielder: "Defensive Midfielder"
    case .centralMidfielder: "Central Midfielder"
    case .attackingMidfielder: "Attacking Midfielder"
    case .leftMidfielder: "Left Midfielder"
    case .rightMidfielder: "Right Midfielder"
    case .leftWing: "Left Wing"
    case .rightWing: "Right Wing"
    case .striker: "Striker"
    case .centerForward: "Center Forward"
    case .goalkeeper: "Goalkeeper"
    }
  }
}

enum PlayerGender: String, CaseIterable, Identifiable, Codable, Sendable {
  case male, female, other, preferNotToSay

  var id: String { rawValue }

  var title: String {
    switch self {
    case .male: "Male"
    case .female: "Female"
    case .other: "Other"
    case .preferNotToSay: "Prefer not to say"
    }
  }
}

struct PlayerProfile: Codable, Equatable, Sendable {
  var name: String
  var birthMonth: Int
  var birthYear: Int
  var position: PlayingPosition?
  var gender: PlayerGender?
  var aspiration: PlayerArchetype?
  var weekly: WeeklyPreferences?
  var combines: [CombineResult]?

  init(name: String = "", birthMonth: Int = 0, birthYear: Int = 0, position: PlayingPosition? = nil, gender: PlayerGender? = nil) {
    self.name = name
    self.birthMonth = birthMonth
    self.birthYear = birthYear
    self.position = position
    self.gender = gender
  }

  func validated(now: Date = .now) throws -> Self {
    var profile = self
    profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !profile.name.isEmpty else { throw ValidationError.missingName }
    guard age(on: now) != nil else { throw ValidationError.invalidBirthDate }
    return profile
  }

  func age(on date: Date = .now) -> Int? {
    guard (1...12).contains(birthMonth), birthYear > 0, date.timeIntervalSinceReferenceDate.isFinite else { return nil }
    let current = Calendar(identifier: .gregorian).dateComponents([.era, .year, .month], from: date)
    guard current.era == 1, let year = current.year, let month = current.month, birthYear <= year else { return nil }
    let age = year - birthYear - (month < birthMonth ? 1 : 0)
    return age >= 0 ? age : nil
  }

  private enum ValidationError: LocalizedError {
    case missingName, invalidBirthDate

    var errorDescription: String? {
      switch self {
      case .missingName: "Enter a player name."
      case .invalidBirthDate: "Choose a valid birth month and year that are not in the future."
      }
    }
  }
}
