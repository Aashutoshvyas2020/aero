import Foundation

@main
struct CareerChecks {
  static func main() throws {
    let path = CommandLine.arguments.dropFirst().first ?? "App/Resources/Catalog/drills.json"
    let definitions = try DrillDefinition.loadCatalog(from: URL(fileURLWithPath: path))
    let catalog = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
    try checkCareer(catalog)
    try checkPartialAssessment(catalog)
    print("Career checks passed.")
  }

  private static func checkCareer(_ catalog: [DrillID: DrillDefinition]) throws {
    let profile = PlayerProfile(name: "Career check", birthMonth: 1, birthYear: 2010,
                                position: .centralMidfielder)
    let start = date("2026-12-01T12:00:00Z")
    let baseline = try DrillID.allCases.enumerated().map { entry in
      try session(entry.element, at: start.addingTimeInterval(Double(entry.offset) * 60), catalog: catalog)
    }
    let handSprint = try session(.sprint10, at: start.addingTimeInterval(12 * 60), catalog: catalog,
                                 method: .handTimed, sprint10: 1.79)
    let handSprint20 = try session(.sprint20, at: start.addingTimeInterval(13 * 60), catalog: catalog,
                                   method: .handTimed, sprint20: 3.0)
    let sameCohortImprovement = try session(.targetShooting, at: date("2026-12-04T12:00:00Z"),
                                            catalog: catalog, shooting: 6)
    let laterCohortImprovement = try session(.targetShooting, at: date("2028-12-04T12:00:00Z"),
                                             catalog: catalog, shooting: 7)
    let sessions = baseline + [handSprint, handSprint20, sameCohortImprovement, laterCohortImprovement]
    let history = try snapshots(for: sessions, profile: profile)
    precondition(history.first(where: { $0.id == handSprint20.id })?.timingMethod == .handTimed,
                 "Frozen snapshots must retain the selected sprint timing scope")
    precondition(history.first(where: { $0.id == baseline.last!.id })?.timingMethod == .electronic,
                 "Electronic timing scope must survive history persistence")
    let report = CareerReport(profile: profile, sessions: sessions, history: history,
                              asOf: date("2028-12-05T12:00:00Z"), catalog: catalog)

    precondition(report.sessions.count == sessions.count, "Only valid saved sessions belong in career history")
    precondition(report.personalRecords.filter { $0.drillID == .sprint10 }.count == 2,
                 "Sprint personal records must keep timing methods separate")
    precondition(Set(report.personalRecords.filter { $0.drillID == .sprint10 }.compactMap(\.timingMethod)) == [.electronic, .handTimed],
                 "Each timing method must retain its own record")
    precondition(report.latestRecord?.drillID == .targetShooting && report.latestRecord?.previousResult == 6,
                 "Record banner must pair the latest record with its prior best")
    precondition(report.measurableAchievementCount > 0, "Record or rating improvements count only when measured")
    precondition(report.ratingPoints.contains { $0.version == "legacy-model" && !$0.hasComparableScope },
                 "Frozen older model snapshots remain visible but incomparable")
    let timingMethods = Set(report.ratingPoints.filter(\.hasComparableScope).compactMap(\.timingMethod))
    precondition(timingMethods == [.electronic, .handTimed],
                 "Complete rating histories must keep sprint timing methods separate")
    let comparable = report.comparablePoints(for: .position(.midfield))
    precondition(comparable.count == 1 && comparable[0].referenceOnly
                 && comparable[0].timingMethod == .handTimed,
                 "Rating trends must not cross model or age-cohort boundaries")

    let deleted = sessions.filter { $0.drillID != .mile }
    let staleHistory = CareerReport(profile: profile, sessions: deleted,
                                    history: history.filter { $0.version == RatingConfiguration.observed.version.model },
                                    asOf: date("2028-12-05T12:00:00Z"), catalog: catalog)
    precondition(staleHistory.ratingPoints.isEmpty && staleHistory.personalRecords.allSatisfy { $0.drillID != .mile },
                 "Deleted raw results cannot survive through frozen snapshots")

    var mixedHistory = history
    mixedHistory.removeAll { $0.id == sessions.last?.id }
    let missingSnapshot = CareerReport(profile: profile, sessions: sessions, history: mixedHistory,
                                       asOf: date("2028-12-05T12:00:00Z"), catalog: catalog)
    precondition(missingSnapshot.latestRecord?.sessionID == sessions.last?.id,
                 "Raw session records remain visible without a frozen rating snapshot")
  }

  private static func checkPartialAssessment(_ catalog: [DrillID: DrillDefinition]) throws {
    let profile = PlayerProfile(name: "Partial", birthMonth: 1, birthYear: 2010, position: .centralMidfielder)
    let partial = try [
      session(.sprint10, at: date("2026-12-01T12:00:00Z"), catalog: catalog),
      session(.juggling, at: date("2026-12-01T13:00:00Z"), catalog: catalog),
    ]
    let history = try snapshots(for: partial, profile: profile)
    let report = CareerReport(profile: profile, sessions: partial, history: history,
                              asOf: date("2026-12-02T12:00:00Z"), catalog: catalog)
    precondition(report.ratingPoints.isEmpty && report.measurableAchievementCount == 0,
                 "Partial attributes cannot become milestones or rating achievements")
  }

  private static func snapshots(for sessions: [DrillSession], profile: PlayerProfile) throws -> [PositionRatingSnapshot] {
    var ledger = AeroRating.Ledger(profile: profile)
    var includedLegacySnapshot = false
    return try sessions.sorted { $0.performedAt < $1.performedAt }.map { session in
      ledger.add(session)
      var snapshot = PositionRatingSnapshot(session: session, rating: ledger.assessment(asOf: session.performedAt))
      if !includedLegacySnapshot && snapshot.coverage == DrillID.allCases.count {
        includedLegacySnapshot = true
        var payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as! [String: Any]
        payload["version"] = "legacy-model"
        snapshot = try JSONDecoder().decode(PositionRatingSnapshot.self, from: JSONSerialization.data(withJSONObject: payload))
      }
      return snapshot
    }
  }

  private static func session(_ id: DrillID, at date: Date, catalog: [DrillID: DrillDefinition],
                              method: TimingMethod = .electronic, sprint10: Double = 1.80,
                              sprint20: Double = 3.2, shooting: Int = 5) throws -> DrillSession {
    let input: DrillInput
    switch id {
    case .sprint10: input = .sprint(times: [sprint10, sprint10 + 0.05, sprint10 + 0.1], method: method)
    case .sprint20: input = .sprint(times: [sprint20, sprint20 + 0.1, sprint20 + 0.2], method: method)
    case .juggling: input = .juggling(touches: 100)
    case .coneSlalom: input = .slalom(trials: [.init(seconds: 7, coneTouches: 0), .init(seconds: 7.2, coneTouches: 0)])
    case .firstTouch: input = .firstTouch(left: 8, right: 9)
    case .longPass: input = .longPass(points: [8, 8, 8, 8, 8, 8, 8, 8, 8, 8])
    case .mile: input = .mile(minutes: 6, seconds: 0)
    case .wallPassing: input = .hits(count: 15)
    case .targetShooting: input = .hits(count: shooting)
    case .weakFootSlalom: input = .slalom(trials: [.init(seconds: 10, coneTouches: 0), .init(seconds: 10.2, coneTouches: 0)])
    case .weakFootWallPassing: input = .hits(count: 15)
    }
    return try DrillSession(drill: catalog[id]!, performedAt: date, input: input)
  }

  private static func date(_ value: String) -> Date {
    ISO8601DateFormatter().date(from: value)!
  }
}
