import Foundation

enum TimingMethod: String, CaseIterable, Identifiable, Codable, Sendable {
  case handTimed, electronic, video

  var id: String { rawValue }

  var title: String {
    switch self {
    case .handTimed: "Hand-timed"
    case .electronic: "Electronic"
    case .video: "Video"
    }
  }

  var abbreviation: String {
    switch self {
    case .handTimed: "H"
    case .electronic: "E"
    case .video: "V"
    }
  }
}

struct SlalomTrial: Codable, Equatable, Sendable {
  let seconds: Double
  let coneTouches: Int
}

enum DrillInput: Codable, Equatable, Sendable {
  case sprint(times: [Double], method: TimingMethod)
  case juggling(touches: Int)
  case slalom(trials: [SlalomTrial])
  case firstTouch(left: Int, right: Int)
  case longPass(points: [Int])
  case mile(minutes: Int, seconds: Double)
  case hits(count: Int)
}

struct DrillSession: Identifiable, Codable, Equatable, Sendable {
  let id: UUID
  let drillID: DrillID
  let performedAt: Date
  let input: DrillInput
  let result: Double
  let protocolVersion: Int
  let notes: String
  let combineID: UUID?
  let visionVersion: Int?

  init(id: UUID = UUID(), drill: DrillDefinition, performedAt: Date, input: DrillInput, notes: String = "",
       combineID: UUID? = nil, visionVersion: Int? = nil) throws {
    result = try Self.deriveResult(drillID: drill.id, date: performedAt, input: input)
    self.id = id
    drillID = drill.id
    self.performedAt = performedAt
    self.input = input
    protocolVersion = drill.protocolVersion
    self.notes = notes
    self.combineID = combineID
    self.visionVersion = visionVersion
    try validateVideoSource()
  }

  var timingMethod: TimingMethod? {
    if case let .sprint(_, method) = input { return method }
    return nil
  }

  private func validateVideoSource() throws {
    if let visionVersion, visionVersion < 1 || (timingMethod != nil && timingMethod != .video) {
      throw ValidationError.invalidInput("Invalid video measurement source.")
    }
  }

  func validate(against drill: DrillDefinition) throws {
    try validateVideoSource()
    guard drill.id == drillID, drill.protocolVersion == protocolVersion else {
      throw ValidationError.incompatibleProtocol
    }
    guard result == (try Self.deriveResult(drillID: drillID, date: performedAt, input: input)) else {
      throw ValidationError.inconsistentResult
    }
  }

  private static func deriveResult(drillID: DrillID, date: Date, input: DrillInput) throws -> Double {
    guard date.timeIntervalSinceReferenceDate.isFinite else { throw ValidationError.invalidDate }
    switch (drillID, input) {
    case (.sprint10, .sprint(let times, _)), (.sprint20, .sprint(let times, _)):
      guard times.count == 3, times.allSatisfy({ $0.isFinite && $0 > 0 }), let fastest = times.min() else {
        throw ValidationError.invalidInput("Enter three positive sprint times in seconds.")
      }
      guard drillID == .sprint10 else { return fastest }
      let rounded = (fastest * 100).rounded() / 100
      guard rounded.isFinite, rounded > 0 else {
        throw ValidationError.invalidInput("Enter a 10m sprint time that can be recorded to the nearest hundredth of a second.")
      }
      return rounded

    case (.juggling, .juggling(let touches)):
      guard touches >= 0, let result = Double(exactly: touches) else {
        throw ValidationError.invalidInput("Enter a valid whole-number touch count of zero or more.")
      }
      return result

    case (.coneSlalom, .slalom(let trials)), (.weakFootSlalom, .slalom(let trials)):
      let error = ValidationError.invalidInput("Enter two positive slalom times and a nonnegative cone-touch count for each run.")
      guard trials.count == 2 else { throw error }
      var best = Double.infinity
      for trial in trials {
        let adjusted = trial.seconds + 0.25 * Double(trial.coneTouches)
        guard trial.seconds > 0, trial.coneTouches >= 0, adjusted.isFinite else { throw error }
        best = min(best, adjusted)
      }
      return best

    case (.firstTouch, .firstTouch(let left, let right)):
      guard (0...10).contains(left), (0...10).contains(right) else {
        throw ValidationError.invalidInput("Enter 0–10 successful first touches for each side.")
      }
      return Double(min(left, right))

    case (.longPass, .longPass(let points)):
      guard points.count == 10, points.allSatisfy({
        switch $0 {
        case 0, 2, 4, 8: true
        default: false
        }
      }) else {
        throw ValidationError.invalidInput("Record 10 long passes worth 0, 2, 4 or 8 points each.")
      }
      return Double(points.reduce(0, +))

    case (.mile, .mile(let minutes, let seconds)):
      guard minutes >= 0, seconds.isFinite, (0..<60).contains(seconds), minutes > 0 || seconds > 0 else {
        throw ValidationError.invalidInput("Enter a positive mile time, with seconds from 0 up to but not including 60.")
      }
      return Double(minutes) * 60 + seconds

    case (.wallPassing, .hits(let count)), (.weakFootWallPassing, .hits(let count)),
         (.targetShooting, .hits(let count)):
      let maximum = drillID == .targetShooting ? 10 : 20
      guard (0...maximum).contains(count) else {
        throw ValidationError.invalidInput("Enter a whole-number count from 0 to \(maximum).")
      }
      return Double(count)

    default:
      throw ValidationError.incompatibleProtocol
    }
  }

  private enum ValidationError: LocalizedError {
    case invalidDate, incompatibleProtocol, inconsistentResult, invalidInput(String)

    var errorDescription: String? {
      switch self {
      case .invalidDate: "The drill session date is invalid."
      case .incompatibleProtocol: "This result does not match the drill protocol."
      case .inconsistentResult: "The saved result does not match the recorded trials."
      case .invalidInput(let message): message
      }
    }
  }
}
