import Foundation

// Upright video coordinates, origin at the top left. Times are seconds from the first frame.
struct FieldPoint: Codable, Equatable, Sendable {
  var x: Double
  var y: Double

  init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

  func distance(to other: Self) -> Double { hypot(x - other.x, y - other.y) }
}

struct VisionSetup: Sendable, Equatable {
  let drill: DrillID
  // Timed: start/finish. Wall and shooting: opposite target corners. First touch: left/right goals.
  // Long pass: centre and outer rim. Mile: crossing line at first.x. Juggling: unused.
  var first = FieldPoint(0.15, 0.75)
  var second = FieldPoint(0.85, 0.75)
  var laps = 1
  var leftFoot: Bool?
  var aspectRatio = 1.0

  // Field coordinates are fractions of different axes. Measure circles in frame heights.
  func imageDistance(_ a: FieldPoint, _ b: FieldPoint) -> Double {
    hypot((a.x - b.x) * aspectRatio, a.y - b.y)
  }

  var cornerRadius: Double {
    min(max(imageDistance(first, second) * 0.12, 0.012), 0.08)
  }
}

struct VisionFrame: Sendable {
  let time: Double
  var hip: FieldPoint?
  var leftAnkle: FieldPoint?
  var rightAnkle: FieldPoint?
  var leftKnee: FieldPoint?
  var rightKnee: FieldPoint?
  var ball: FieldPoint?
  var ballRadius: Double?
  var multiplePlayers = false
}

struct VisionSeries: Codable, Equatable {
  var times: [Double] = []
  var penalties: [Int] = []
  var recovery: RecoveryClock?
}

struct VisionEstimate: Sendable, Equatable {
  // A timed clip contributes one trial. Counts are never inferred from an empty track.
  var start: Double?
  var finish: Double?
  var count: Int?
  var rightCount: Int?
  var points: [Int] = []
  var events: [Double] = []
  var warning: String?

  func input(for drill: DrillID, series: VisionSeries) throws -> DrillInput {
    switch drill {
    case .sprint10, .sprint20:
      return .sprint(times: series.times, method: .video)
    case .coneSlalom, .weakFootSlalom:
      guard series.times.count == series.penalties.count else { throw ReviewError.incomplete }
      return .slalom(trials: zip(series.times, series.penalties).map { SlalomTrial(seconds: $0, coneTouches: $1) })
    case .mile:
      guard let total = series.times.first, total.isFinite, total > 0, total < Double(Int.max) / 100 else {
        throw ReviewError.incomplete
      }
      let hundredths = Int((total * 100).rounded())
      return .mile(minutes: hundredths / 6000, seconds: Double(hundredths % 6000) / 100)
    case .longPass:
      return .longPass(points: points)
    case .firstTouch:
      guard let count, let rightCount else { throw ReviewError.incomplete }
      return .firstTouch(left: count, right: rightCount)
    case .juggling:
      guard let count else { throw ReviewError.incomplete }
      return .juggling(touches: count)
    case .wallPassing, .targetShooting, .weakFootWallPassing:
      guard let count else { throw ReviewError.incomplete }
      return .hits(count: count)
    }
  }

  private enum ReviewError: LocalizedError {
    case incomplete
    var errorDescription: String? { "Check the missing result before saving." }
  }
}
