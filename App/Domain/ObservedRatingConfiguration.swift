struct RatingVersion: Codable, Equatable, Sendable {
  // Bump whenever benchmarks, selection rules, normalization or role weights change.
  let model: String
  let benchmark: String
  let ageGroupMapping: String
  let membership: String
  let weights: String
  let algorithm: String
  let benchmarkAges: ClosedRange<Int>
  let observedProfileGroup: String
  let source: String
  let sourceDate: String
  let timingMethod: TimingMethod?
  let crossCohortApplicabilityVerified: Bool
  let weightsAreFittedCandidate: Bool
}

enum BenchmarkUnit: String, Sendable {
  case seconds = "s"
  case touches
  case successfulReps = "successful reps"
  case points = "pts"
  case accuratePasses = "accurate passes"
  case goals
}

struct BenchmarkBand: Sendable {
  let poor: Double
  let good: Double

  fileprivate init(_ endpoints: (Double, Double)) {
    poor = endpoints.0
    good = endpoints.1
  }
}

struct DrillBenchmark: Sendable {
  let attribute: Attribute
  let unit: BenchmarkUnit
  let lowerIsBetter: Bool
  let bands: [BenchmarkBand]

  init(
    _ attribute: Attribute,
    _ unit: BenchmarkUnit,
    lowerIsBetter: Bool,
    _ bronze: (Double, Double),
    _ silver: (Double, Double),
    _ gold: (Double, Double),
    _ platinum: (Double, Double)
  ) {
    self.attribute = attribute
    self.unit = unit
    self.lowerIsBetter = lowerIsBetter
    bands = [.init(bronze), .init(silver), .init(gold), .init(platinum)]
  }
}

struct RatingConfiguration: Sendable {
  let version: RatingVersion
  let protocolVersion: Int
  let drills: [DrillID: DrillBenchmark]
  let positionWeights: [PlayingPosition: PositionWeightSet]

  var benchmarkAges: ClosedRange<Int> { version.benchmarkAges }

  static let observed: Self = {
    var weights: [PlayingPosition: PositionWeightSet] = [:]
    for role in PositionRole.allCases {
      for position in role.positions {
        weights[position] = try! PositionWeightSet(position: position, weights: role.weights, version: role.weightVersion)
      }
    }
    return Self(
      version: .init(
        model: "1.0",
        benchmark: "observed-16-17-v1",
        ageGroupMapping: "observed-ui-16-17-v1",
        membership: "observed-drill-membership-v1",
        weights: "\(PositionRole.midfieldFit)+\(PositionRole.estimates)",
        algorithm: "linear-medal-fixed-denominator-v1",
        benchmarkAges: 16...17,
        observedProfileGroup: "U15",
        source: "Visible benchmark screens and controlled on-device observations",
        sourceDate: "2026-12-06",
        timingMethod: nil,
        crossCohortApplicabilityVerified: false,
        weightsAreFittedCandidate: true
      ),
      protocolVersion: 1,
      drills: [
        .sprint10: .init(.speed, .seconds, lowerIsBetter: true, (1.92, 1.83), (1.82, 1.73), (1.72, 1.64), (1.63, 1.58)),
        .sprint20: .init(.speed, .seconds, lowerIsBetter: true, (3.70, 3.31), (3.30, 3.01), (3.00, 2.86), (2.85, 2.75)),
        .juggling: .init(.ballControl, .touches, lowerIsBetter: false, (20, 44), (45, 89), (90, 149), (150, 1500)),
        .coneSlalom: .init(.ballControl, .seconds, lowerIsBetter: true, (10.5, 9.1), (9, 7.6), (7.5, 6.6), (6.5, 6.0)),
        .firstTouch: .init(.ballControl, .successfulReps, lowerIsBetter: false, (5, 6), (7, 8), (9, 9), (10, 10)),
        .longPass: .init(.passing, .points, lowerIsBetter: false, (26, 39), (40, 53), (54, 65), (66, 80)),
        .wallPassing: .init(.passing, .accuratePasses, lowerIsBetter: false, (12, 15), (16, 17), (18, 19), (20, 20)),
        .targetShooting: .init(.shooting, .goals, lowerIsBetter: false, (3, 5), (6, 7), (8, 9), (10, 10)),
        .weakFootSlalom: .init(.weakFoot, .seconds, lowerIsBetter: true, (13, 11.1), (11, 9.1), (9, 8.1), (8, 7.5)),
        .weakFootWallPassing: .init(.weakFoot, .accuratePasses, lowerIsBetter: false, (9, 12), (13, 16), (17, 18), (19, 20)),
        .mile: .init(.physical, .seconds, lowerIsBetter: true, (440, 401), (400, 366), (365, 336), (335, 280)),
      ],
      positionWeights: weights
    )
  }()
}
