import Foundation

enum TrainingObjective: String, CaseIterable, Identifiable {
  case current, best, balanced
  static let storageKey = "trainingObjective"
  var id: Self { self }

  var title: String {
    switch self {
    case .current: "Improve my current position"
    case .best: "Develop my best position"
    case .balanced: "Become more balanced"
    }
  }

  func target(for rating: AeroRating) -> PositionRole? {
    switch self {
    case .current: rating.preferred
    case .best: rating.rankings.first?.role
    case .balanced: nil
    }
  }
}

struct RecommendedDrill: Identifiable, Equatable {
  let id: DrillID
  let attribute: Attribute
  let role: PositionRole?
  let best: Double?
  let goal: Double?
  let method: TimingMethod?
  let score: Int?
  let repeatBest: Bool
  // Internal ordering signal, not a forecast to show the player.
  let simulatedGain: Double?
}

enum TrainingRecommendationEngine {
  private struct Candidate {
    let drill: RecommendedDrill
    let priority: Double
    let marginal: Double
    let lastAttempt: Date
  }

  static func plan(
    for rating: AeroRating,
    target: PositionRole?,
    limit: Int = 4,
    aspiration: PlayerArchetype? = nil
  ) -> [RecommendedDrill] {
    let config = RatingConfiguration.observed
    let weights = target?.weights
    let position = target?.positions.first
    let current = rating.rankings.first { $0.role == target }?.score.raw
    var bests = AeroRating.scoringInputs(rating.records)
    var candidates: [Candidate] = []
    for id in DrillID.allCases {
      guard let test = config.drills[id] else { continue }
      let attribute = test.attribute
      let weight = weights?[attribute] ?? 1
      let score = rating.snapshot.attributes[attribute]?.measured
      let record = rating.records[id]
      let method = attribute == .speed ? rating.timingMethod : nil
      let goal = record.flatMap { nextTarget(for: id, best: $0.best, test: test) }
      var gain: Double?
      var marginal = 0.0
      var priority: Double
      if let goal, let score {
        let original = bests[id]
        bests[id] = goal
        let simulation = RatingEngine.calculate(personalBests: bests, position: position)
        bests[id] = original
        let change = max(0, (simulation.attributes[attribute]?.measured?.raw ?? score.raw) - score.raw)
        if let current, let projected = simulation.overall { gain = max(0, projected.raw - current) }
        marginal = gain ?? weight * change
        // Limit the influence of coarse medal thresholds. Weakness and relevance dominate.
        let opportunity = weight * max(0, 99 - score.raw)
        priority = opportunity * (1 + 0.25 * marginal / (1 + marginal))
        if target == nil { priority = opportunity }
      } else if record == nil {
        // Establish an untested attribute before filling in another drill for a known one.
        priority = (score == nil ? 300 : 200) + weight
      } else {
        priority = 0
      }
      if let aspiration { priority *= 0.75 + 2 * aspiration.weights[attribute]! }
      let repeatBest = record.map { $0.latest != $0.best } ?? false
      let drill = RecommendedDrill(id: id, attribute: attribute, role: target, best: record?.best,
                                   goal: goal, method: method, score: score?.displayed,
                                   repeatBest: repeatBest, simulatedGain: gain)
      candidates.append(Candidate(drill: drill, priority: priority, marginal: marginal, lastAttempt: record?.date ?? .distantPast))
    }
    candidates.sort { lhs, rhs in
      if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
      if lhs.marginal != rhs.marginal { return lhs.marginal > rhs.marginal }
      if lhs.drill.repeatBest != rhs.drill.repeatBest { return lhs.drill.repeatBest }
      return lhs.lastAttempt < rhs.lastAttempt
    }
    // Diversify within assessments, then within practice. Never displace a missing test with a retest.
    var plan: [RecommendedDrill] = []
    for assessment in [true, false] {
      var covered: Set<Attribute> = []
      var repeats: [RecommendedDrill] = []
      for candidate in candidates where (candidate.drill.best == nil) == assessment {
        let drill = candidate.drill
        if candidate.priority > 0, covered.insert(drill.attribute).inserted { plan.append(drill) }
        else { repeats.append(drill) }
      }
      plan.append(contentsOf: repeats)
      if plan.count >= limit { break }
    }
    return Array(plan.prefix(max(0, limit)))
  }

  private static func nextTarget(for id: DrillID, best: Double, test: DrillBenchmark) -> Double? {
    let ceiling = test.bands[3].good
    if test.lowerIsBetter {
      guard best > ceiling else { return nil }
      let quantum: Double = switch id {
      case .mile: 1
      case .sprint10, .sprint20: 0.01
      default: 0.1
      }
      // Move roughly an eighth of one medal band, on a recordable time increment.
      let band = test.bands.first { best > $0.good } ?? test.bands[3]
      let step = max(quantum, min(best * 0.02, (band.poor - band.good) / 8))
      let next = ((best - step) / quantum).rounded() * quantum
      return max(ceiling, next)
    }
    guard best < ceiling else { return nil }
    switch id {
    case .juggling: return min(ceiling, best + min(25, max(1, (best * 0.1).rounded())))
    case .longPass: return best == 76 ? 80 : best + 2 // Ten 0/2/4/8-point passes can’t total 78.
    default: return best + 1
    }
  }
}
