import Foundation

@main
struct ScoutReportChecks {
  static func main() throws {
    let path = CommandLine.arguments.dropFirst().first ?? "App/Resources/Catalog/drills.json"
    let catalog = Dictionary(uniqueKeysWithValues: try DrillDefinition.loadCatalog(from: URL(fileURLWithPath: path)).map { ($0.id, $0) })
    let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 10, day: 1))!
    let player = PlayerProfile(name: "Scout", birthMonth: 1, birthYear: 2010, position: .centralMidfielder)

    let empty = AeroRating(profile: player, sessions: [], asOf: date)
    precondition(empty.records.isEmpty && empty.scores.isEmpty && empty.selectedRating == nil)
    precondition(ScoutReportAnalysis.extremes(in: [:]) == nil)
    precondition(ScoutReportAnalysis.observations(for: empty) == ["No drill results yet."])
    let emptyReference = AeroRating(
      profile: PlayerProfile(name: "Scout", birthMonth: 1, birthYear: 2008),
      sessions: [],
      asOf: date
    )
    precondition(emptyReference.referenceOnly)
    precondition(ScoutReportAnalysis.observations(for: emptyReference) == ["No drill results yet."])

    let partialSessions = [try session(.juggling, date: date, catalog: catalog)]
    let partial = AeroRating(profile: player, sessions: partialSessions, asOf: date)
    precondition(partial.records.count == 1 && partial.scores.count == 1 && partial.selectedRating == nil)
    precondition(ScoutReportAnalysis.observations(for: partial).first == "1 of 6 attributes measured across 1 of 11 drills.")

    let extremes = ScoutReportAnalysis.extremes(in: [.speed: 90, .passing: 20, .shooting: 90, .physical: 20])!
    precondition(extremes.highestAttributes == [.shooting, .speed] && extremes.lowestScore == 20)
    precondition(extremes.lowestAttributes == [.passing, .physical] && extremes.highestScore == 90)
    let tied = ScoutReportAnalysis.extremes(in: [.passing: 60, .shooting: 60])!
    precondition(tied.highestAttributes == [.passing, .shooting] && tied.lowestAttributes == [.passing, .shooting])

    let completeSessions = try DrillID.allCases.enumerated().map { index, id in
      try session(id, date: date.addingTimeInterval(Double(index)), catalog: catalog)
    }
    let complete = AeroRating(profile: player, sessions: completeSessions, asOf: date.addingTimeInterval(20))
    precondition(complete.snapshot.isComplete && complete.records.count == DrillID.allCases.count)
    precondition(complete.selectedRating != nil && complete.rankings.count == PositionRole.allCases.count)
    let focus = TrainingRecommendationEngine.plan(for: complete, target: .midfield, limit: 1)[0].attribute
    precondition(ScoutReportAnalysis.observations(for: complete).contains { $0.contains("Focus on \(focus.title) for Central Midfielder") })

    let noPreferredPosition = PlayerProfile(name: "Scout", birthMonth: 1, birthYear: 2010)
    let noPositionRating = AeroRating(profile: noPreferredPosition, sessions: completeSessions, asOf: date.addingTimeInterval(20))
    precondition(noPositionRating.selectedRating == nil && noPositionRating.rankings.count == PositionRole.allCases.count)

    let referencePlayer = PlayerProfile(name: "Scout", birthMonth: 1, birthYear: 2008, position: .centralMidfielder)
    let reference = AeroRating(profile: referencePlayer, sessions: completeSessions, asOf: date.addingTimeInterval(20))
    precondition(reference.referenceOnly && reference.selectedRating != nil)
    precondition(ScoutReportAnalysis.observations(for: reference).last == "Reference-only estimate is outside the 16–17 benchmark cohort.")
    print("Scout report checks passed.")
  }

  private static func session(_ id: DrillID, date: Date, catalog: [DrillID: DrillDefinition]) throws -> DrillSession {
    let input: DrillInput = switch id {
    case .sprint10, .sprint20: .sprint(times: [2, 2.1, 2.2], method: .handTimed)
    case .juggling: .juggling(touches: 30)
    case .coneSlalom, .weakFootSlalom: .slalom(trials: [SlalomTrial(seconds: 10, coneTouches: 0), SlalomTrial(seconds: 11, coneTouches: 0)])
    case .firstTouch: .firstTouch(left: 8, right: 7)
    case .longPass: .longPass(points: Array(repeating: 4, count: 10))
    case .mile: .mile(minutes: 7, seconds: 0)
    case .wallPassing, .weakFootWallPassing: .hits(count: 10)
    case .targetShooting: .hits(count: 4)
    }
    return try DrillSession(drill: catalog[id]!, performedAt: date, input: input)
  }
}
