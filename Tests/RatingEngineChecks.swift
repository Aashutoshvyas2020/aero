import Foundation

@main
struct RatingEngineChecks {
  static func main() throws {
    let path = CommandLine.arguments.dropFirst().first ?? "App/Resources/Catalog/drills.json"
    let catalog = try DrillDefinition.loadCatalog(from: URL(fileURLWithPath: path))
    precondition(RatingConfiguration.observed.benchmarkAges == 16...17, "Benchmark cohort changed")
    try checkBenchmarks(catalog)
    let drills = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
    try checkSequence(drills)
    try checkSessions(drills)
    try checkInvalidInputs()
    checkCoverage()
    checkPositions()
    print("Rating engine checks passed.")
  }

  private static func checkBenchmarks(_ catalog: [DrillDefinition]) throws {
    let endpoints: [DrillID: [(poor: Double, good: Double)]] = [
      .sprint10: [(1.92, 1.83), (1.82, 1.73), (1.72, 1.64), (1.63, 1.58)],
      .sprint20: [(3.70, 3.31), (3.30, 3.01), (3.00, 2.86), (2.85, 2.75)],
      .juggling: [(20, 44), (45, 89), (90, 149), (150, 1500)],
      .coneSlalom: [(10.5, 9.1), (9.0, 7.6), (7.5, 6.6), (6.5, 6.0)],
      .firstTouch: [(5, 6), (7, 8), (9, 9), (10, 10)],
      .longPass: [(26, 39), (40, 53), (54, 65), (66, 80)],
      .wallPassing: [(12, 15), (16, 17), (18, 19), (20, 20)],
      .targetShooting: [(3, 5), (6, 7), (8, 9), (10, 10)],
      .weakFootSlalom: [(13, 11.1), (11, 9.1), (9, 8.1), (8, 7.5)],
      .weakFootWallPassing: [(9, 12), (13, 16), (17, 18), (19, 20)],
      .mile: [(440, 401), (400, 366), (365, 336), (335, 280)]
    ]
    let tierScores: [(poor: Double, good: Double)] = [(0, 24), (25, 49), (50, 74), (75, 99)]
    let catalogIDs = Set(catalog.map(\.id))
    let benchmarks = RatingConfiguration.observed.drills
    precondition(Set(endpoints.keys) == catalogIDs && Set(benchmarks.keys) == catalogIDs, "Benchmark and catalog drills differ")
    for drill in catalog {
      let benchmark = benchmarks[drill.id]!
      precondition(benchmark.attribute == drill.attribute && benchmark.lowerIsBetter == drill.lowerIsBetter,
                   "\(drill.id) disagrees with catalog membership or direction")
      let bands = endpoints[drill.id]!
      for (index, band) in bands.enumerated() {
        let tier = tierScores[index]
        let poorScore = band.poor == band.good ? tier.good : tier.poor
        expectNear(try RatingEngine.normalize(band.poor, drill: drill.id), poorScore, "\(drill.id) tier \(index) poor endpoint")
        expectNear(try RatingEngine.normalize(band.good, drill: drill.id), tier.good, "\(drill.id) tier \(index) good endpoint")
      }
      let direction = drill.lowerIsBetter ? -1.0 : 1.0
      expectNear(try RatingEngine.normalize(bands[0].poor - direction, drill: drill.id), 0, "\(drill.id) worse than Bronze")
      expectNear(try RatingEngine.normalize(bands[3].good + direction, drill: drill.id), 99, "\(drill.id) better than Platinum")
      let snapshot = RatingEngine.calculate(personalBests: [drill.id: bands[3].good], position: nil)
      for attribute in Attribute.allCases {
        let expected = attribute == drill.attribute ? 1 : 0
        precondition(snapshot.attributes[attribute]?.scoredDrills == expected, "\(drill.id) disagrees with catalog membership")
      }
    }

    expectNear(try RatingEngine.normalize(1.80, drill: .sprint10), 91.0 / 3, "1.80-second sprint")
    expectNear(try RatingEngine.normalize(1.70, drill: .sprint10), 56, "1.70-second sprint")
    expectNear(try RatingEngine.normalize(1.60, drill: .sprint10), 89.4, "1.60-second sprint")
    expectNear(try RatingEngine.normalize(1.73 - 0.5e-9, drill: .sprint10), 49, "Silver endpoint noise")
    expectNear(try RatingEngine.normalize(9 + 0.5e-9, drill: .firstTouch), 74, "Single-value Gold endpoint noise")
  }

  private static func checkSequence(_ catalog: [DrillID: DrillDefinition]) throws {
    let rows: [(drill: DrillID, attempt: Double, attribute: Int, displayedOVR: Int, rawOVR: Double)] = [
      (.sprint10, 1.80, 15, 1, 1.2891666667),
      (.sprint20, 3.30, 27, 2, 2.3516666667),
      (.sprint10, 1.73, 37, 3, 3.145),
      // The next two OVRs are model outputs, not separately read observations.
      (.sprint10, 1.90, 37, 3, 3.145),
      (.sprint10, 1.70, 40, 3, 3.4425),
      (.sprint10, 1.60, 57, 4, 4.862),
      (.sprint20, 2.75, 94, 8, 8.007),
      (.sprint10, 1.58, 99, 8, 8.415),
      (.juggling, 1500, 33, 16, 16.83),
      (.mile, 280, 99, 31, 31.185),
      (.longPass, 80, 49, 43, 43.8075),
      (.targetShooting, 10, 99, 56, 56.1825),
      (.weakFootWallPassing, 20, 49, 62, 62.865),
      (.wallPassing, 15, 61, 65, 65.925),
      (.wallPassing, 16, 62, 66, 66.0525),
      (.firstTouch, 8, 49, 70, 70.2175)
    ]
    var bests: [DrillID: Double] = [:]
    for (index, row) in rows.enumerated() {
      let drill = catalog[row.drill]!
      bests[drill.id] = try RatingEngine.updatePersonalBest(
        previous: bests[drill.id], candidate: row.attempt, lowerIsBetter: drill.lowerIsBetter
      )
      let snapshot = RatingEngine.calculate(personalBests: bests, position: .centralMidfielder)
      let context = "Sequential row \(index + 1) (\(drill.id))"
      precondition(snapshot.attributes[drill.attribute]?.value?.displayed == row.attribute, "\(context): wrong attribute display")
      expectRating(snapshot.overall, row.rawOVR, row.displayedOVR, "\(context) OVR")
    }
    precondition(bests == [
      .sprint10: 1.58, .sprint20: 2.75, .juggling: 1500, .firstTouch: 8, .longPass: 80,
      .wallPassing: 16, .targetShooting: 10, .weakFootWallPassing: 20, .mile: 280
    ], "Unexpected final personal bests")
    expectNear(try RatingEngine.updatePersonalBest(previous: 16, candidate: 15, lowerIsBetter: false), 16, "Worse passing attempt")

    let final = RatingEngine.calculate(personalBests: bests, position: .centralMidfielder)
    let expected: [(attribute: Attribute, raw: Double, displayed: Int)] = [
      (.passing, 62, 62), (.shooting, 99, 99), (.ballControl, 148.0 / 3, 49),
      (.speed, 99, 99), (.weakFoot, 49.5, 49), (.physical, 99, 99)
    ]
    for (attribute, raw, displayed) in expected {
      expectRating(final.attributes[attribute]?.value, raw, displayed, "Final \(attribute)")
    }
  }

  private static func checkSessions(_ drills: [DrillID: DrillDefinition]) throws {
    let dates = ISO8601DateFormatter()
    let now = dates.date(from: "2026-12-06T12:00:00Z")!
    let inBand = dates.date(from: "2026-11-22T12:00:00Z")!
    let beforeBand = dates.date(from: "2026-09-22T12:00:00Z")!
    let future = dates.date(from: "2026-12-07T12:00:00Z")!
    let profile = PlayerProfile(name: "Fixture", birthMonth: 10, birthYear: 2010, position: .centralMidfielder)
    let best = try DrillSession(drill: drills[.sprint10]!, performedAt: inBand,
                                input: .sprint(times: [1.73, 1.91, 1.90], method: .handTimed))
    let slower = try DrillSession(drill: drills[.sprint10]!, performedAt: now,
                                  input: .sprint(times: [1.90, 1.94, 1.92], method: .handTimed))
    let prior = try DrillSession(drill: drills[.sprint10]!, performedAt: beforeBand,
                                 input: .sprint(times: [1.58, 1.63, 1.68], method: .handTimed))
    let later = try DrillSession(drill: drills[.sprint20]!, performedAt: future,
                                 input: .sprint(times: [2.75, 3.10, 3.12], method: .handTimed))
    let split = try DrillSession(drill: drills[.sprint20]!, performedAt: inBand,
                                 input: .sprint(times: [3.30, 3.40, 3.50], method: .electronic))
    let measuredZero = try DrillSession(drill: drills[.targetShooting]!, performedAt: inBand, input: .hits(count: 0))
    let eligible = [slower, prior, later, best, measuredZero]
    let snapshot = AeroRating.snapshot(for: profile, sessions: eligible, asOf: now)
    expectRating(snapshot?.attributes[.speed]?.value, 24.5, 24, "In-cohort eligible PB")
    expectRating(snapshot?.overall, 2.0825, 2, "Estimate from eligible sessions")
    precondition(snapshot?.attributes[.shooting]?.scoredDrills == 1)
    expectRating(snapshot?.attributes[.shooting]?.value, 0, 0, "Measured zero")
    precondition(snapshot?.attributes[.passing]?.scoredDrills == 0)

    let afterDelete = AeroRating.snapshot(for: profile, sessions: [slower], asOf: now)
    expectRating(afterDelete?.attributes[.speed]?.value, 8.0 / 3, 2, "Next best after deletion")
    let mixed = AeroRating.snapshot(for: profile, sessions: [best, split, measuredZero], asOf: now)
    precondition(mixed?.attributes[.speed]?.value == nil && mixed?.overall == nil, "No mixed-method ratings")
    expectRating(mixed?.attributes[.shooting]?.value, 0, 0, "Unaffected attribute still scores")

    var different = profile
    different.position = .defensiveMidfielder
    let unsupportedPosition = AeroRating.snapshot(for: different, sessions: eligible, asOf: now)
    precondition(unsupportedPosition?.overall == nil && unsupportedPosition?.attributes == snapshot?.attributes)
    for year in [2008, 2011] {
      different.birthYear = year
      precondition(AeroRating.snapshot(for: different, sessions: eligible, asOf: now) == nil, "No cohort extrapolation")
    }
  }

  private static func checkInvalidInputs() throws {
    reject("sprint benchmark gap") { _ = try RatingEngine.normalize(1.825, drill: .sprint10) }
    reject("sprint result beyond endpoint tolerance") { _ = try RatingEngine.normalize(1.73 - 2e-9, drill: .sprint10) }
    reject("gap between single-value bands") { _ = try RatingEngine.normalize(9.5, drill: .firstTouch) }
    for invalid in [Double.nan, .infinity, -.infinity] {
      reject("nonfinite result \(invalid)") { _ = try RatingEngine.normalize(invalid, drill: .sprint10) }
      reject("nonfinite personal-best candidate \(invalid)") {
        _ = try RatingEngine.updatePersonalBest(previous: 1.73, candidate: invalid, lowerIsBetter: true)
      }
      reject("nonfinite previous personal best \(invalid)") {
        _ = try RatingEngine.updatePersonalBest(previous: invalid, candidate: 1.73, lowerIsBetter: true)
      }
    }

    let weights: [Attribute: Double] = [.passing: 1, .shooting: 0, .ballControl: 0, .speed: 0, .weakFoot: 0, .physical: 0]
    let nearUnitSum = weights.merging([.passing: 1 - 0.5e-9]) { _, replacement in replacement }
    _ = try PositionWeightSet(position: .centralMidfielder, weights: nearUnitSum, version: "checks")
    let invalidWeights = [
      weights.filter { $0.key != .physical },
      weights.merging([.passing: 1.01, .shooting: -0.01]) { _, replacement in replacement },
      weights.merging([.passing: 1 - 2e-9]) { _, replacement in replacement },
      weights.merging([.passing: .nan]) { _, replacement in replacement },
      weights.merging([.passing: .infinity]) { _, replacement in replacement }
    ]
    for invalid in invalidWeights {
      reject("invalid weights \(invalid)") {
        _ = try PositionWeightSet(position: .centralMidfielder, weights: invalid, version: "checks")
      }
    }
  }

  private static func checkCoverage() {
    let totals: [Attribute: Int] = [.passing: 2, .shooting: 1, .ballControl: 3, .speed: 2, .weakFoot: 2, .physical: 1]
    let empty = RatingEngine.calculate(personalBests: [:], position: .centralMidfielder)
    for (attribute, total) in totals {
      let rating = empty.attributes[attribute]
      precondition(rating?.scoredDrills == 0 && rating?.totalDrills == total, "Wrong empty \(attribute) coverage")
      expectRating(rating?.value, 0, 0, "Empty \(attribute)")
    }
    expectRating(empty.overall, 0, 0, "Empty OVR")

    let zero = RatingEngine.calculate(personalBests: [.sprint10: 1.92], position: .centralMidfielder)
    precondition(zero.attributes[.speed]?.scoredDrills == 1, "A measured zero must count toward coverage")
    expectRating(zero.attributes[.speed]?.value, 0, 0, "Measured zero")
    expectRating(zero.overall, 0, 0, "Measured zero OVR")

    let partial = RatingEngine.calculate(personalBests: [.sprint20: 2.75, .juggling: 1500], position: .centralMidfielder)
    expectRating(partial.attributes[.speed]?.value, 49.5, 49, "One of two drills scored")
    expectRating(partial.attributes[.ballControl]?.value, 33, 33, "One of three drills scored")
    precondition(partial.attributes[.speed]?.scoredDrills == 1 && partial.attributes[.speed]?.totalDrills == 2)
    precondition(partial.attributes[.ballControl]?.scoredDrills == 1 && partial.attributes[.ballControl]?.totalDrills == 3)

    let invalid: [(best: Double?, unavailable: Set<DrillID>)] = [
      (1.825, []), (.nan, []), (.infinity, []), (-.infinity, []),
      (nil, [.sprint10]), (1.58, [.sprint10])
    ]
    for input in invalid {
      var bests: [DrillID: Double] = [.sprint20: 2.75, .juggling: 1500]
      bests[.sprint10] = input.best
      let snapshot = RatingEngine.calculate(personalBests: bests, unavailable: input.unavailable, position: .centralMidfielder)
      let speed = snapshot.attributes[.speed]
      precondition(speed?.value == nil && speed?.scoredDrills == 1 && speed?.totalDrills == 2, "Unavailable result must not be a measured zero")
      precondition(snapshot.overall == nil, "Unavailable result must block OVR")
      expectRating(snapshot.attributes[.ballControl]?.value, 33, 33, "Unaffected attribute")
    }

    let atEight = 3.0 + 2.0 / 3.0
    let noise = RatingEngine.calculate(personalBests: [.targetShooting: atEight.nextDown], position: .centralMidfielder)
    let shooting = noise.attributes[.shooting]?.value
    expectRating(shooting, 8, 8, "Attribute floor tolerates floating-point noise")
    expectRating(noise.overall, 1, 1, "OVR floor tolerates floating-point noise")
    precondition((shooting?.raw ?? 8) < 8 && (noise.overall?.raw ?? 1) < 1, "Raw values must not be rounded")
    let below = RatingEngine.calculate(personalBests: [.targetShooting: atEight - 1e-8], position: .centralMidfielder)
    precondition(below.attributes[.shooting]?.value?.displayed == 7 && below.overall?.displayed == 0, "Floor must not round a result below tolerance")
  }

  private static func checkPositions() {
    let bests: [DrillID: Double] = [.sprint10: 1.60, .sprint20: 3.30]
    let midfield = RatingEngine.calculate(personalBests: bests, position: .centralMidfielder)
    expectRating(midfield.overall, 4.862, 4, "Central midfielder before switching")
    expectRating(midfield.attributes[.speed]?.value, 57.2, 57, "Speed before switching")
    let unsupported: [PlayingPosition?] = [nil] + PlayingPosition.allCases.filter { $0 != .centralMidfielder }.map(Optional.some)
    for position in unsupported {
      let snapshot = RatingEngine.calculate(personalBests: bests, position: position)
      precondition(snapshot.overall == nil, "Unexpected weights for \(String(describing: position))")
      precondition(snapshot.attributes == midfield.attributes, "Position change must preserve attribute scores and coverage")
    }
    let restored = RatingEngine.calculate(personalBests: bests, position: .centralMidfielder)
    precondition(restored == midfield, "Switching back must restore the same rating")
  }

  private static func expectRating(_ actual: RatingValue?, _ raw: Double, _ displayed: Int, _ context: String) {
    expectNear(actual?.raw, raw, context)
    precondition(actual?.displayed == displayed, "\(context): expected display \(displayed), got \(String(describing: actual?.displayed))")
  }

  private static func expectNear(_ actual: Double?, _ expected: Double, _ context: String) {
    precondition(actual.map { abs($0 - expected) <= 1e-9 } == true, "\(context): expected \(expected), got \(String(describing: actual))")
  }

  private static func reject(_ context: String, _ action: () throws -> Void) {
    do {
      try action()
    } catch {
      return
    }
    preconditionFailure("Expected rejection: \(context)")
  }
}
