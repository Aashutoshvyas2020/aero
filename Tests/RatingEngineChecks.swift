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
    try checkPositions(drills)
    try checkRecommendations(drills)
    try checkGuidedSession(drills)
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
    let sessions = try completeSessions(drills, at: inBand)
    let complete = AeroRating(profile: profile, sessions: sessions, asOf: now)
    precondition(complete.snapshot.isComplete && complete.selectedRating != nil)
    precondition(complete.rankings.count == PositionRole.allCases.count)
    precondition(complete.records.count == DrillID.allCases.count && !complete.referenceOnly)
    precondition(complete.preferred == .midfield, "Assessment must preserve preferred position")
    for attribute in Attribute.allCases {
      precondition(complete.snapshot.attributes[attribute]?.measured != nil, "Missing measured \(attribute)")
    }

    let partial = AeroRating(profile: profile, sessions: Array(sessions.prefix(2)), asOf: now)
    precondition(!partial.snapshot.isComplete && partial.selectedRating == nil && partial.rankings.isEmpty)
    precondition(partial.snapshot.attributes.values.contains { $0.scoredDrills > 0 && $0.measured != nil })
    precondition(partial.preferred == .midfield)
    let zero = try DrillSession(drill: drills[.targetShooting]!, performedAt: inBand, input: .hits(count: 0))
    let zeroRating = AeroRating(profile: profile, sessions: [zero], asOf: now)
    precondition(zeroRating.snapshot.attributes[.shooting]?.scoredDrills == 1)
    expectNear(zeroRating.snapshot.attributes[.shooting]?.measured?.raw, 0, "Measured zero")
    let missing = AeroRating(profile: profile, sessions: [], asOf: now)
    precondition(missing.records.isEmpty && missing.selectedRating == nil && missing.rankings.isEmpty)
    precondition(missing.snapshot.attributes.values.allSatisfy { $0.measured == nil })
    let assessments = TrainingRecommendationEngine.plan(for: partial, target: partial.preferred)
    precondition(assessments.count == 4 && assessments.allSatisfy { partial.records[$0.id] == nil && $0.simulatedGain == nil })
    let loneSprint = AeroRating(profile: profile, sessions: [sessions.first { $0.drillID == .sprint10 }!], asOf: now)
    precondition(loneSprint.scores[.speed] == 56, "An untested sprint must not halve a measured score")
    let gap = try DrillSession(drill: drills[.coneSlalom]!, performedAt: inBand,
                               input: .slalom(trials: [.init(seconds: 7.54, coneTouches: 0), .init(seconds: 8, coneTouches: 1)]))
    let gapRating = AeroRating(profile: profile, sessions: [gap], asOf: now)
    precondition(gapRating.scores[.ballControl] == 50 && gapRating.records[.coneSlalom]?.best == 7.54)

    let best = try DrillSession(drill: drills[.sprint10]!, performedAt: inBand,
                                input: .sprint(times: [1.73, 1.91, 1.90], method: .handTimed))
    let split = try DrillSession(drill: drills[.sprint20]!, performedAt: inBand,
                                 input: .sprint(times: [3.30, 3.40, 3.50], method: .electronic))
    let mixed = AeroRating(profile: profile, sessions: [best, split, zero], asOf: now)
    precondition(mixed.snapshot.attributes[.speed]?.value == nil && mixed.snapshot.overall == nil)
    expectNear(mixed.snapshot.attributes[.shooting]?.measured?.raw, 0, "Unaffected measured zero")
    let e10 = try DrillSession(drill: drills[.sprint10]!, performedAt: now,
                               input: .sprint(times: [1.70, 1.75, 1.80], method: .electronic))
    let paired = AeroRating(profile: profile, sessions: [best, split, e10], asOf: now)
    precondition(paired.timingMethod == .electronic && paired.snapshot.attributes[.speed]?.value != nil)

    let timedOut = try DrillSession(drill: drills[.sprint20]!, performedAt: future,
                                    input: .sprint(times: [2.75, 3.10, 3.12], method: .handTimed))
    precondition(AeroRating(profile: profile, sessions: [timedOut], asOf: now).records.isEmpty)
    let older = PlayerProfile(name: "Fixture", birthMonth: 10, birthYear: 2008, position: .centralMidfielder)
    let reference = AeroRating(profile: older, sessions: sessions, asOf: now)
    precondition(reference.referenceOnly && reference.snapshot.isComplete)
    let younger = PlayerProfile(name: "Fixture", birthMonth: 10, birthYear: 2011, position: .centralMidfielder)
    precondition(AeroRating(profile: younger, sessions: sessions, asOf: now).referenceOnly)
    precondition(!AeroRating(profile: profile, sessions: sessions, asOf: now).referenceOnly)
    let historical = try DrillSession(drill: drills[.sprint10]!, performedAt: beforeBand,
                                      input: .sprint(times: [1.58, 1.63, 1.68], method: .handTimed))
    precondition(AeroRating(profile: profile, sessions: [historical], asOf: now).records.isEmpty)
  }

  private static func completeSessions(_ drills: [DrillID: DrillDefinition], at date: Date) throws -> [DrillSession] {
    try DrillID.allCases.map { id in
      let input: DrillInput = switch id {
      case .sprint10: .sprint(times: [1.70, 1.75, 1.80], method: .handTimed)
      case .sprint20: .sprint(times: [3.00, 3.05, 3.10], method: .handTimed)
      case .juggling: .juggling(touches: 100)
      case .coneSlalom, .weakFootSlalom:
        .slalom(trials: [.init(seconds: 8.0, coneTouches: 0), .init(seconds: 8.2, coneTouches: 0)])
      case .firstTouch: .firstTouch(left: 8, right: 8)
      case .longPass: .longPass(points: [8, 8, 8, 8, 8, 4, 4, 4, 4, 4])
      case .wallPassing, .weakFootWallPassing: .hits(count: 16)
      case .targetShooting: .hits(count: 7)
      case .mile: .mile(minutes: 6, seconds: 0)
      }
      return try DrillSession(drill: drills[id]!, performedAt: date, input: input)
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

  private static func checkPositions(_ drills: [DrillID: DrillDefinition]) throws {
    let config = RatingConfiguration.observed
    let outfield = Set(PlayingPosition.allCases.filter { $0 != .goalkeeper })
    precondition(Set(config.positionWeights.keys) == outfield && outfield.count == 14)
    for (position, weights) in config.positionWeights {
      precondition(Set(weights.weights.keys) == Set(Attribute.allCases), "\(position) missing an attribute weight")
      expectNear(weights.weights.values.reduce(0, +), 1, "\(position) weight total")
    }
    for role in PositionRole.allCases {
      let mirrorSets = role.positions.compactMap { config.positionWeights[$0] }
      precondition(mirrorSets.count == role.positions.count)
      precondition(mirrorSets.dropFirst().allSatisfy { $0.weights == mirrorSets[0].weights },
                   "\(role) mirror positions must share weights")
    }

    let date = ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!
    let profile = PlayerProfile(name: "Fixture", birthMonth: 10, birthYear: 2010, position: .centralMidfielder)
    let sessions = try completeSessions(drills, at: date)
    let baseline = AeroRating(profile: profile, sessions: sessions, asOf: date)
    let improvements: [Attribute: (DrillID, DrillInput)] = [
      .passing: (.longPass, .longPass(points: Array(repeating: 8, count: 10))),
      .shooting: (.targetShooting, .hits(count: 10)),
      .ballControl: (.juggling, .juggling(touches: 150)),
      .speed: (.sprint10, .sprint(times: [1.58, 1.60, 1.62], method: .handTimed)),
      .weakFoot: (.weakFootWallPassing, .hits(count: 20)),
      .physical: (.mile, .mile(minutes: 4, seconds: 40))
    ]
    for (attribute, (id, input)) in improvements {
      let better = try DrillSession(drill: drills[id]!, performedAt: date, input: input)
      let changed = AeroRating(profile: profile, sessions: sessions + [better], asOf: date)
      for role in PositionRole.allCases {
        let before = baseline.rankings.first { $0.role == role }!.score.raw
        let after = changed.rankings.first { $0.role == role }!.score.raw
        precondition(after >= before, "\(attribute) improvement lowered \(role) score")
      }
    }
  }

  private static func checkRecommendations(_ drills: [DrillID: DrillDefinition]) throws {
    let date = ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!
    let profile = PlayerProfile(name: "Fixture", birthMonth: 10, birthYear: 2010, position: .centralMidfielder)
    let baselineSessions = try completeSessions(drills, at: date)
    let baseline = AeroRating(profile: profile, sessions: baselineSessions, asOf: date)
    let shuffled = AeroRating(profile: profile, sessions: Array(baselineSessions.reversed()), asOf: date)
    let sameRecords = DrillID.allCases.allSatisfy { id in
      guard let lhs = baseline.records[id], let rhs = shuffled.records[id] else { return false }
      return lhs.best == rhs.best && lhs.latest == rhs.latest && lhs.date == rhs.date
    }
    precondition(baseline.snapshot == shuffled.snapshot && sameRecords &&
                 baseline.rankings == shuffled.rankings, "Session order must not change assessment")
    precondition(baseline.preferred == .midfield && baseline.snapshot.position == .centralMidfielder)

    let current = TrainingObjective.current.target(for: baseline)
    let best = TrainingObjective.best.target(for: baseline)
    let balanced = TrainingObjective.balanced.target(for: baseline)
    precondition(current == .midfield && best == baseline.rankings.first?.role && balanced == nil)
    let currentPlan = TrainingRecommendationEngine.plan(for: baseline, target: current)
    let bestPlan = TrainingRecommendationEngine.plan(for: baseline, target: best)
    let balancedPlan = TrainingRecommendationEngine.plan(for: baseline, target: balanced)
    precondition(!currentPlan.isEmpty && !bestPlan.isEmpty && !balancedPlan.isEmpty)
    precondition(currentPlan.allSatisfy { $0.role == current } && bestPlan.allSatisfy { $0.role == best })
    precondition(balancedPlan.allSatisfy { $0.role == nil })
    let attack = TrainingRecommendationEngine.plan(for: baseline, target: .striker)
    let defense = TrainingRecommendationEngine.plan(for: baseline, target: .centerBack)
    precondition(attack.first?.attribute == .shooting && defense.first?.attribute != .shooting)
    precondition(balancedPlan.first?.score == baseline.scores.values.min())
    precondition(currentPlan == TrainingRecommendationEngine.plan(for: shuffled, target: current))
    precondition(currentPlan.count == 4 && Set(currentPlan.map(\.id)).count == 4)
    for item in currentPlan {
      var bests = baseline.records.mapValues(\.best)
      bests[item.id] = item.goal
      let result = RatingEngine.calculate(personalBests: bests, position: profile.position)
      expectNear(item.simulatedGain, result.overall!.raw - baseline.snapshot.overall!.raw, "Simulated improvement")
    }
    for preference in [PlayingPosition?.none, .goalkeeper] {
      var other = profile
      other.position = preference
      let assessment = AeroRating(profile: other, sessions: baselineSessions, asOf: date)
      precondition(assessment.selectedRating == nil && assessment.rankings.count == 10)
      precondition(TrainingObjective.current.target(for: assessment) == nil && assessment.snapshot.position == preference)
    }

    var improvedSessions = baselineSessions.filter { $0.drillID != .targetShooting }
    improvedSessions.append(try DrillSession(drill: drills[.targetShooting]!, performedAt: date,
                                             input: .hits(count: 0)))
    let improvedZero = AeroRating(profile: profile, sessions: improvedSessions, asOf: date)
    let later = date.addingTimeInterval(1)
    improvedSessions.append(try DrillSession(drill: drills[.targetShooting]!, performedAt: later,
                                             input: .hits(count: 10)))
    let improved = AeroRating(profile: profile, sessions: improvedSessions, asOf: later)
    precondition(improved.snapshot.attributes[.shooting]!.measured!.raw >
                 improvedZero.snapshot.attributes[.shooting]!.measured!.raw)
    precondition(improved.preferred == baseline.preferred, "New PB must not change preferred position")
    precondition(improved.rankings.map(\.role) != improvedZero.rankings.map(\.role), "New PB must affect role order")
    let zeroPlan = TrainingRecommendationEngine.plan(for: improvedZero, target: .striker)
    let improvedPlan = TrainingRecommendationEngine.plan(for: improved, target: .striker)
    precondition(zeroPlan.first?.id == .targetShooting && !improvedPlan.map(\.id).contains(.targetShooting))
    precondition(improvedPlan.contains { $0.simulatedGain != nil }, "Repeat recommendation must include simulation")
  }

  private static func checkGuidedSession(_ drills: [DrillID: DrillDefinition]) throws {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let player = PlayerProfile(name: "Fixture", birthMonth: 1, birthYear: 2001, position: .striker)
    let empty = AeroRating(profile: player, sessions: [], asOf: date)
    let plan = TrainingRecommendationEngine.plan(for: empty, target: empty.preferred)
    var run = TrainingRun(plan: plan)
    let samples = try completeSessions(drills, at: date)
    let results = try run.steps.map { step in
      let input = samples.first { $0.drillID == step.drill }!.input
      return try DrillSession(id: step.id, drill: drills[step.drill]!, performedAt: date, input: input)
    }
    precondition(run.completed(in: samples).isEmpty, "Unrelated attempts must not skip planned drills")
    run.rest = RecoveryClock(duration: 60, at: date)
    run.rest?.togglePause(at: date.addingTimeInterval(20))
    let paused = try JSONDecoder().decode(TrainingRun.self, from: JSONEncoder().encode(run))
    precondition(paused.rest?.remaining(at: date.addingTimeInterval(300)) == 40)
    run.rest?.togglePause(at: date.addingTimeInterval(300))
    precondition(run.rest?.remaining(at: date.addingTimeInterval(305)) == 35)
    precondition(run.rest?.remaining(at: date.addingTimeInterval(400)) == 0)
    let partial = [results[0], results[1]]
    let updated = AeroRating(profile: player, sessions: partial, asOf: date)
    precondition(paused.plan(for: updated).map(\.id) == plan.map(\.id), "A live session must not reorder after a save")
    precondition(paused.next(after: paused.completed(in: partial)) == 2)
    precondition(paused.next(after: paused.completed(in: results)) == nil)
    precondition(paused.next(after: paused.completed(in: Array(results.dropFirst()))) == 0, "Deleted results reopen their step")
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
