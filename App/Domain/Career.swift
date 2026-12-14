import Foundation

struct CareerRatingPoint: Identifiable, Equatable, Sendable {
  let snapshot: PositionRatingSnapshot
  let metric: CareerMetric
  let value: Int
  let timingMethod: TimingMethod?
  let hasComparableScope: Bool

  var id: String { "\(snapshot.id.uuidString)-\(metric.id)" }
  var date: Date { snapshot.date }
  var version: String { snapshot.version }
  var referenceOnly: Bool { snapshot.referenceOnly }
}

enum CareerMetric: Hashable, Identifiable, Sendable {
  case position(PositionRole)
  case attribute(Attribute)

  var id: String {
    switch self {
    case .position(let role): "position-\(role.rawValue)"
    case .attribute(let attribute): "attribute-\(attribute.rawValue)"
    }
  }

  var title: String {
    switch self {
    case .position(let role): "\(role.title) OVR"
    case .attribute(let attribute): attribute.title
    }
  }
}

struct CareerRecord: Identifiable, Equatable, Sendable {
  let sessionID: UUID
  let drillID: DrillID
  let timingMethod: TimingMethod?
  let result: Double
  let previousResult: Double?
  let date: Date

  var id: UUID { sessionID }
  var improvement: Double? { previousResult.map { abs($0 - result) } }
}

struct CareerRatingImprovement: Identifiable, Equatable, Sendable {
  let sessionID: UUID
  let date: Date
  let metric: CareerMetric
  let previousValue: Int
  let value: Int
  let version: String
  let referenceOnly: Bool
  let timingMethod: TimingMethod?

  var id: String { "\(sessionID.uuidString)-\(metric.id)" }
}

struct CareerTimelineEvent: Identifiable, Equatable, Sendable {
  let session: DrillSession
  let personalRecord: CareerRecord?
  let ratingImprovements: [CareerRatingImprovement]
  let ratingPoint: CareerRatingPoint?

  var id: UUID { session.id }
}

struct CareerTarget: Equatable, Sendable {
  let metric: CareerMetric
  let current: Int?
  let next: Int?
  let drillID: DrillID?
  let attribute: Attribute?

  var progress: Double? { current.map { Double($0) / 99 } }
}

struct CareerReport: Sendable {
  let sessions: [DrillSession]
  let timeline: [CareerTimelineEvent]
  let personalRecords: [CareerRecord]
  let latestRecord: CareerRecord?
  let ratingPoints: [CareerRatingPoint]
  let measurableAchievementCount: Int

  private let availableDrills: [Attribute: [DrillID]]
  private let drillCounts: [DrillID: Int]

  init(profile: PlayerProfile, sessions: [DrillSession], history: [PositionRatingSnapshot],
       asOf date: Date, catalog: [DrillID: DrillDefinition]) {
    var seen: Set<UUID> = []
    let validSessions = sessions.filter { session in
      guard session.performedAt <= date, seen.insert(session.id).inserted,
            let drill = catalog[session.drillID] else { return false }
      return (try? session.validate(against: drill)) != nil
    }.sorted {
      $0.performedAt == $1.performedAt ? $0.id.uuidString < $1.id.uuidString : $0.performedAt < $1.performedAt
    }
    self.sessions = validSessions

    let sessionsByID = Dictionary(uniqueKeysWithValues: validSessions.map { ($0.id, $0) })
    var pairedSnapshots: [UUID: PositionRatingSnapshot] = [:]
    for snapshot in history {
      guard let session = sessionsByID[snapshot.id], snapshot.isValid(for: session) else { continue }
      pairedSnapshots[snapshot.id] = snapshot
    }

    var priorRecords: [RecordKey: DrillSession] = [:]
    var currentRecords: [RecordKey: DrillSession] = [:]
    var priorRatings: [RatingScope: [CareerMetric: Int]] = [:]
    var points: [CareerRatingPoint] = []
    var events: [CareerTimelineEvent] = []
    var ledger = AeroRating.Ledger(profile: profile)
    var achievementCount = 0

    for session in validSessions {
      let drill = catalog[session.drillID]!
      let recordKey = RecordKey(drillID: session.drillID, timingMethod: session.timingMethod,
                                protocolVersion: session.protocolVersion)
      let previousRecord = priorRecords[recordKey]
      let setsRecord = previousRecord.map {
        drill.lowerIsBetter ? session.result < $0.result : session.result > $0.result
      } ?? true
      let record = setsRecord
        ? CareerRecord(sessionID: session.id, drillID: session.drillID, timingMethod: session.timingMethod,
                       result: session.result, previousResult: previousRecord?.result, date: session.performedAt)
        : nil
      if setsRecord {
        priorRecords[recordKey] = session
        currentRecords[recordKey] = session
        if record?.improvement != nil { achievementCount += 1 }
      }

      ledger.add(session)
      var point: CareerRatingPoint?
      var improvements: [CareerRatingImprovement] = []
      if let snapshot = pairedSnapshots[session.id], Self.isComplete(snapshot) {
        let assessment = ledger.assessment(asOf: session.performedAt)
        let isCurrentModel = snapshot.version == RatingConfiguration.observed.version.model
        let matchesReplay = snapshot.coverage == assessment.records.count
          && snapshot.referenceOnly == assessment.referenceOnly
          && snapshot.attributes == assessment.scores
          && snapshot.positions == Dictionary(uniqueKeysWithValues: assessment.rankings.map { ($0.role, $0.score.displayed) })
        if !isCurrentModel || matchesReplay {
          let timingMethod = isCurrentModel && matchesReplay ? assessment.timingMethod : nil
          let comparable = isCurrentModel && matchesReplay
          for metric in Self.metrics {
            guard let value = Self.value(for: metric, in: snapshot) else { continue }
            let ratingPoint = CareerRatingPoint(snapshot: snapshot, metric: metric, value: value,
                                                timingMethod: timingMethod, hasComparableScope: comparable)
            points.append(ratingPoint)
            if case .position(let role) = metric, profile.position?.role == role { point = ratingPoint }
            guard comparable else { continue }
            let scope = RatingScope(version: snapshot.version, referenceOnly: snapshot.referenceOnly, timingMethod: timingMethod)
            var previous = priorRatings[scope, default: [:]]
            if let old = previous[metric], value > old {
              improvements.append(CareerRatingImprovement(sessionID: session.id, date: session.performedAt,
                                                            metric: metric, previousValue: old, value: value,
                                                            version: snapshot.version, referenceOnly: snapshot.referenceOnly,
                                                            timingMethod: timingMethod))
              achievementCount += 1
            }
            previous[metric] = value
            priorRatings[scope] = previous
          }
        }
      }
      events.append(CareerTimelineEvent(session: session, personalRecord: record,
                                        ratingImprovements: improvements, ratingPoint: point))
    }

    timeline = Array(events.reversed())
    personalRecords = currentRecords.values.map { session in
      CareerRecord(sessionID: session.id, drillID: session.drillID, timingMethod: session.timingMethod,
                   result: session.result, previousResult: nil, date: session.performedAt)
    }.sorted {
      $0.date == $1.date ? $0.drillID.rawValue < $1.drillID.rawValue : $0.date > $1.date
    }
    latestRecord = events.reversed().compactMap(\.personalRecord).first
    ratingPoints = points
    measurableAchievementCount = achievementCount
    availableDrills = Dictionary(grouping: catalog.values, by: \.attribute)
      .mapValues { $0.map(\.id).sorted { $0.rawValue < $1.rawValue } }
    drillCounts = Dictionary(grouping: validSessions, by: \.drillID).mapValues(\.count)
  }

  func latestPoint(for metric: CareerMetric) -> CareerRatingPoint? {
    ratingPoints.last { $0.metric == metric }
  }

  func comparablePoints(for metric: CareerMetric) -> [CareerRatingPoint] {
    guard let latest = ratingPoints.last(where: { $0.metric == metric && $0.hasComparableScope }) else { return [] }
    return ratingPoints.filter {
      $0.metric == metric && $0.hasComparableScope && $0.version == latest.version
        && $0.referenceOnly == latest.referenceOnly && $0.timingMethod == latest.timingMethod
    }
  }

  func target(for metric: CareerMetric) -> CareerTarget {
    let latest = latestPoint(for: metric)
    let attribute: Attribute?
    switch metric {
    case .attribute(let selected): attribute = selected
    case .position(let role):
      attribute = Attribute.allCases.min { lhs, rhs in
        let left = latest?.snapshot.attributes[lhs].map { role.weights[lhs, default: 0] * Double(99 - $0) }
        let right = latest?.snapshot.attributes[rhs].map { role.weights[rhs, default: 0] * Double(99 - $0) }
        return switch (left, right) {
        case let (left?, right?) where left != right: left > right
        case (nil, nil): (drillCountsFor(lhs) ?? 0) < (drillCountsFor(rhs) ?? 0)
        case (nil, _?): true
        case (_?, nil): false
        default: lhs.rawValue < rhs.rawValue
        }
      }
    }
    let current = latest.flatMap { Self.value(for: metric, in: $0.snapshot) }
    let next = current.flatMap { $0 < 99 ? $0 + 1 : nil }
    let drill = next == nil && current != nil ? nil : attribute.flatMap { attribute in
      availableDrills[attribute]?.min { lhs, rhs in
        let left = drillCounts[lhs, default: 0], right = drillCounts[rhs, default: 0]
        return left == right ? lhs.rawValue < rhs.rawValue : left < right
      }
    }
    return CareerTarget(metric: metric, current: current, next: next, drillID: drill, attribute: attribute)
  }

  private func drillCountsFor(_ attribute: Attribute) -> Int? {
    availableDrills[attribute]?.reduce(0) { $0 + drillCounts[$1, default: 0] }
  }

  private static let metrics: [CareerMetric] =
    PositionRole.allCases.map(CareerMetric.position) + Attribute.allCases.map(CareerMetric.attribute)

  private static func isComplete(_ snapshot: PositionRatingSnapshot) -> Bool {
    snapshot.coverage == DrillID.allCases.count && snapshot.positions.count == PositionRole.allCases.count
      && snapshot.attributes.count == Attribute.allCases.count
  }

  private static func value(for metric: CareerMetric, in snapshot: PositionRatingSnapshot) -> Int? {
    switch metric {
    case .position(let role): snapshot.positions[role]
    case .attribute(let attribute): snapshot.attributes[attribute]
    }
  }

  private struct RecordKey: Hashable {
    let drillID: DrillID
    let timingMethod: TimingMethod?
    let protocolVersion: Int
  }

  private struct RatingScope: Hashable {
    let version: String
    let referenceOnly: Bool
    let timingMethod: TimingMethod?
  }

}
