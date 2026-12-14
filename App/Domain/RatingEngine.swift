private let ratingEpsilon = 1e-9

enum RatingError: Error, Equatable, Sendable {
  case nonFiniteResult
  case unconfiguredDrill(DrillID)
  case benchmarkGap(DrillID)
  case invalidPositionWeights
}

struct PositionWeightSet: Sendable {
  let position: PlayingPosition
  let weights: [Attribute: Double]
  let version: String

  init(position: PlayingPosition, weights: [Attribute: Double], version: String) throws {
    var sum = 0.0
    for attribute in Attribute.allCases {
      guard let weight = weights[attribute], weight.isFinite, weight >= 0 else {
        throw RatingError.invalidPositionWeights
      }
      sum += weight
    }
    guard abs(sum - 1) <= ratingEpsilon else { throw RatingError.invalidPositionWeights }
    self.position = position
    self.weights = weights
    self.version = version
  }

  func score(_ attributes: [Attribute: AttributeRating]) -> RatingValue? {
    var raw = 0.0
    for attribute in Attribute.allCases {
      guard let value = attributes[attribute]?.value, let weight = weights[attribute] else { return nil }
      raw += value.raw * weight
    }
    return RatingValue(raw: raw)
  }
}

struct RatingValue: Equatable, Sendable {
  let raw: Double
  var displayed: Int { Int((raw + ratingEpsilon).rounded(.down)) }
}

struct AttributeRating: Equatable, Sendable {
  let value: RatingValue?
  let scoredDrills: Int
  let totalDrills: Int

  // The observed CM sequence counts earned credit against the full drill set.
  // Provisional feedback uses only measured results, never missing drills.
  var measured: RatingValue? {
    guard scoredDrills > 0, let value else { return nil }
    if scoredDrills == totalDrills { return value }
    return RatingValue(raw: value.raw * Double(totalDrills) / Double(scoredDrills))
  }
}

struct RatingSnapshot: Equatable, Sendable {
  let attributes: [Attribute: AttributeRating]
  let overall: RatingValue?
  let position: PlayingPosition?
  let version: RatingVersion

  var isComplete: Bool {
    attributes.values.allSatisfy { $0.value != nil && $0.scoredDrills == $0.totalDrills }
  }
}

enum RatingEngine {
  static func normalize(_ value: Double, drill: DrillID, using configuration: RatingConfiguration = .observed) throws -> Double {
    guard let benchmark = configuration.drills[drill] else { throw RatingError.unconfiguredDrill(drill) }
    return try normalize(value, drill: drill, benchmark: benchmark)
  }

  static func updatePersonalBest(previous: Double?, candidate: Double, lowerIsBetter: Bool) throws -> Double {
    guard candidate.isFinite, previous?.isFinite ?? true else { throw RatingError.nonFiniteResult }
    guard let previous else { return candidate }
    return lowerIsBetter ? min(previous, candidate) : max(previous, candidate)
  }

  static func calculate(
    personalBests: [DrillID: Double],
    unavailable: Set<DrillID> = [],
    position: PlayingPosition?,
    using configuration: RatingConfiguration = .observed
  ) -> RatingSnapshot {
    var tallies: [Attribute: Tally] = [:]
    for drill in DrillID.allCases {
      guard let benchmark = configuration.drills[drill] else { continue }
      var tally = tallies[benchmark.attribute, default: Tally()]
      tally.totalDrills += 1
      if unavailable.contains(drill) {
        tally.isUnavailable = true
      } else if let best = personalBests[drill] {
        if let score = try? normalize(best, drill: drill, benchmark: benchmark) {
          tally.score += score
          tally.scoredDrills += 1
        } else {
          tally.isUnavailable = true
        }
      }
      tallies[benchmark.attribute] = tally
    }

    var attributes: [Attribute: AttributeRating] = [:]
    for attribute in Attribute.allCases {
      let tally = tallies[attribute, default: Tally()]
      let value = tally.isUnavailable || tally.totalDrills == 0
        ? nil : RatingValue(raw: tally.score / Double(tally.totalDrills))
      attributes[attribute] = AttributeRating(value: value, scoredDrills: tally.scoredDrills, totalDrills: tally.totalDrills)
    }

    let overall = position.flatMap { configuration.positionWeights[$0]?.score(attributes) }
    return RatingSnapshot(attributes: attributes, overall: overall, position: position, version: configuration.version)
  }

  private static func normalize(_ value: Double, drill: DrillID, benchmark: DrillBenchmark) throws -> Double {
    guard value.isFinite else { throw RatingError.nonFiniteResult }
    for (tier, band) in benchmark.bands.enumerated() {
      let lowerBound = min(band.poor, band.good) - ratingEpsilon
      let upperBound = max(band.poor, band.good) + ratingEpsilon
      guard value >= lowerBound, value <= upperBound else { continue }
      let base = Double(25 * tier)
      if band.poor == band.good { return base + 24 }
      let progress = (value - band.poor) / (band.good - band.poor)
      return base + 24 * min(1, max(0, progress))
    }

    let worst = benchmark.bands[0].poor
    let best = benchmark.bands[3].good
    if benchmark.lowerIsBetter ? value > worst : value < worst { return 0 }
    if benchmark.lowerIsBetter ? value < best : value > best { return 99 }
    throw RatingError.benchmarkGap(drill)
  }

  private struct Tally {
    var score = 0.0
    var scoredDrills = 0
    var totalDrills = 0
    var isUnavailable = false
  }
}
