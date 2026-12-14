import Foundation

struct PositionFit: Identifiable, Equatable, Sendable {
  let role: PositionRole
  let score: RatingValue
  var id: PositionRole { role }
}

struct AttributeImpact: Identifiable, Sendable {
  let attribute: Attribute
  let weight: Double
  let score: RatingValue?
  var id: Attribute { attribute }
  var contribution: Double? { score.map { weight * $0.raw } }
  var opportunity: Double? { score.map { weight * (99 - $0.raw) } }
}

struct AeroRating: Sendable {
  struct Record: Sendable {
    var best: Double
    var latest: Double
    var date: Date
  }

  let snapshot: RatingSnapshot
  let records: [DrillID: Record]
  let timingMethod: TimingMethod?
  let referenceOnly: Bool
  let rankings: [PositionFit]

  var preferred: PositionRole? { snapshot.position?.role }
  var selectedRating: Int? { snapshot.isComplete ? snapshot.overall?.displayed : nil }
  var scores: [Attribute: Int] { snapshot.attributes.compactMapValues { $0.measured?.displayed } }

  func impacts(for role: PositionRole) -> [AttributeImpact] {
    let weights = role.weights
    return Attribute.allCases.map {
      AttributeImpact(attribute: $0, weight: weights[$0]!, score: snapshot.attributes[$0]?.measured)
    }
  }

  init(profile: PlayerProfile, sessions: [DrillSession], asOf date: Date) {
    var ledger = Ledger(profile: profile)
    for session in sessions where session.performedAt <= date { ledger.add(session) }
    self = ledger.assessment(asOf: date)
  }

  private init(position: PlayingPosition?, book: RecordBook, referenceOnly: Bool) {
    self.referenceOnly = referenceOnly
    let method = book.preferredTiming
    timingMethod = method
    var records = book.untimed
    if let method, let sprints = book.sprints[method] { records.merge(sprints) { _, new in new } }
    self.records = records
    let unavailable = Set(book.sprints.values.flatMap(\.keys)).subtracting(records.keys)
    let snapshot = RatingEngine.calculate(personalBests: Self.scoringInputs(records), unavailable: unavailable, position: position)
    self.snapshot = snapshot
    guard snapshot.isComplete else {
      rankings = []
      return
    }
    let weights = RatingConfiguration.observed.positionWeights
    rankings = PositionRole.allCases.compactMap { role in
      weights[role.positions[0]]?.score(snapshot.attributes).map { PositionFit(role: role, score: $0) }
    }.sorted { lhs, rhs in
      // Noise around a shared score must not decide a training objective.
      let left = (lhs.score.raw * 1e9).rounded()
      let right = (rhs.score.raw * 1e9).rounded()
      if left != right { return left > right }
      return lhs.role == position?.role && rhs.role != position?.role
    }
  }

  static func scoringInputs(_ records: [DrillID: Record]) -> [DrillID: Double] {
    var inputs = records.mapValues(\.best)
    // Slalom penalties and unrounded times can land between printed medal bands.
    for (id, record) in records {
      guard let drill = RatingConfiguration.observed.drills[id], drill.lowerIsBetter else { continue }
      for (slower, faster) in zip(drill.bands, drill.bands.dropFirst())
        where record.best < slower.good && record.best > faster.poor {
        inputs[id] = record.best - faster.poor < slower.good - record.best ? faster.poor : slower.good
      }
    }
    return inputs
  }

  /// Incremental replay uses exactly the same records as a live assessment.
  struct Ledger {
    let profile: PlayerProfile
    private var all = RecordBook()
    private var cohort = RecordBook()

    init(profile: PlayerProfile) { self.profile = profile }

    mutating func add(_ session: DrillSession) {
      let configuration = RatingConfiguration.observed
      guard session.protocolVersion == configuration.protocolVersion,
            let benchmark = configuration.drills[session.drillID],
            let age = profile.age(on: session.performedAt) else { return }
      all.add(session, benchmark: benchmark)
      if configuration.benchmarkAges.contains(age) { cohort.add(session, benchmark: benchmark) }
    }

    func assessment(asOf date: Date) -> AeroRating {
      let inCohort = profile.age(on: date).map(RatingConfiguration.observed.benchmarkAges.contains) == true
      return AeroRating(position: profile.position, book: inCohort ? cohort : all, referenceOnly: !inCohort)
    }
  }

  private struct RecordBook {
    var untimed: [DrillID: Record] = [:]
    var sprints: [TimingMethod: [DrillID: Record]] = [:]

    // Never combine hand and electronic times. Prefer a matching pair, then the most recent method.
    var preferredTiming: TimingMethod? {
      TimingMethod.allCases.filter { sprints[$0] != nil }.max { lhs, rhs in
        let a = sprints[lhs]!, b = sprints[rhs]!
        if a.count != b.count { return a.count < b.count }
        return a.values.map(\.date).max()! < b.values.map(\.date).max()!
      }
    }

    mutating func add(_ session: DrillSession, benchmark: DrillBenchmark) {
      let id = session.drillID
      let previous = session.timingMethod.flatMap { sprints[$0]?[id] } ?? untimed[id]
      guard let best = try? RatingEngine.updatePersonalBest(previous: previous?.best, candidate: session.result,
                                                          lowerIsBetter: benchmark.lowerIsBetter) else { return }
      var record = Record(best: best, latest: session.result, date: session.performedAt)
      if let previous, previous.date > record.date || (previous.date == record.date &&
          (benchmark.lowerIsBetter ? previous.latest < record.latest : previous.latest > record.latest)) {
        record.latest = previous.latest
        record.date = previous.date
      }
      if let method = session.timingMethod { sprints[method, default: [:]][id] = record }
      else { untimed[id] = record }
    }
  }
}
