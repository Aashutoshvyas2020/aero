import Foundation

@main
struct PlayerDNAChecks {
  static func main() throws {
    let path = CommandLine.arguments.dropFirst().first ?? "App/Resources/Catalog/drills.json"
    let definitions = try DrillDefinition.loadCatalog(from: URL(fileURLWithPath: path))
    let catalog = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
    try checkProfiles(catalog)
    try checkAspirations(catalog)
    print("Player DNA checks passed.")
  }

  private static func checkProfiles(_ catalog: [DrillID: DrillDefinition]) throws {
    for style in PlayerArchetype.allCases {
      let weights = style.weights
      precondition(Set(weights.keys) == Set(Attribute.allCases), "Each style must distribute across all six Aero skills")
      precondition(abs(weights.values.reduce(0, +) - 1) < 1e-9, "Style weights must form a distribution")
      precondition(style.focusAttributes.count == 3, "Each style must expose three defining skills")
    }

    let date = date("2026-12-06T12:00:00Z")
    let profile = PlayerProfile(name: "Fixture", birthMonth: 10, birthYear: 2010)
    let empty = AeroRating(profile: profile, sessions: [], asOf: date)
    precondition(PlayerDNA.matches(for: empty).isEmpty, "Missing results must never count as zero skill")

    let partialIDs = Attribute.allCases.compactMap { attribute in
      DrillID.allCases.first { catalog[$0]?.attribute == attribute }
    }
    let partial = try partialIDs.map { id in try session(id, catalog: catalog, at: date) }
    let partialRating = AeroRating(profile: profile, sessions: partial, asOf: date)
    precondition(partialRating.snapshot.attributes.values.allSatisfy { $0.measured != nil })
    precondition(!partialRating.snapshot.isComplete && PlayerDNA.matches(for: partialRating).isEmpty,
                 "A partial drill set must not be classified as a complete style")

    let complete = try completeSessions(catalog, at: date)
    let rating = AeroRating(profile: profile, sessions: complete, asOf: date)
    let matches = PlayerDNA.matches(for: rating)
    precondition(rating.snapshot.isComplete && matches.count == PlayerArchetype.allCases.count)
    precondition(matches.allSatisfy { (0...100).contains($0.percent) }, "Style overlap must be a percent")
    for (first, next) in zip(matches, matches.dropFirst()) {
      precondition(first.percent >= next.percent, "Style matches must be ordered by skill-mix overlap")
    }
    let scores = Attribute.allCases.map { rating.snapshot.attributes[$0]!.measured!.raw }
    let total = scores.reduce(0, +)
    for match in matches {
      let overlap = zip(Attribute.allCases, scores).reduce(0.0) { value, item in
        value + min(item.1 / total, match.style.weights[item.0]!)
      }
      precondition(match.percent == Int((overlap * 100).rounded()), "Match percent must compare six-skill distributions")
    }

    let zeroResults = try DrillID.allCases.map { id in try session(id, catalog: catalog, at: date, zero: true) }
    let zeroRating = AeroRating(profile: profile, sessions: zeroResults, asOf: date)
    precondition(PlayerDNA.matches(for: zeroRating).isEmpty, "No measurable skill distribution must not create a style")
  }

  private static func checkAspirations(_ catalog: [DrillID: DrillDefinition]) throws {
    let date = date("2026-12-06T12:00:00Z")
    let profile = PlayerProfile(name: "Fixture", birthMonth: 10, birthYear: 2010)
    let empty = AeroRating(profile: profile, sessions: [], asOf: date)
    let missingCreative = TrainingRecommendationEngine.plan(for: empty, target: nil, limit: DrillID.allCases.count,
                                                              aspiration: .creativeWinger)
    let missingFinisher = TrainingRecommendationEngine.plan(for: empty, target: nil, limit: DrillID.allCases.count,
                                                              aspiration: .clinicalFinisher)
    precondition(missingCreative.map(\.id) != missingFinisher.map(\.id),
                 "An aspiration must guide recommendations when assessments are missing")
    precondition(TrainingRecommendationEngine.plan(for: empty, target: nil) ==
                 TrainingRecommendationEngine.plan(for: empty, target: nil, aspiration: nil),
                 "No aspiration must preserve default recommendations")

    let rating = AeroRating(profile: profile, sessions: try completeSessions(catalog, at: date), asOf: date)
    let matureCreative = TrainingRecommendationEngine.plan(for: rating, target: nil, limit: DrillID.allCases.count,
                                                             aspiration: .creativeWinger)
    let matureFinisher = TrainingRecommendationEngine.plan(for: rating, target: nil, limit: DrillID.allCases.count,
                                                             aspiration: .clinicalFinisher)
    precondition(matureCreative.map(\.id) != matureFinisher.map(\.id),
                 "An aspiration must guide recommendations after assessments mature")
    precondition(TrainingRecommendationEngine.plan(for: rating, target: nil) ==
                 TrainingRecommendationEngine.plan(for: rating, target: nil, aspiration: nil),
                 "No aspiration must preserve mature recommendations")
  }

  private static func completeSessions(_ catalog: [DrillID: DrillDefinition], at date: Date) throws -> [DrillSession] {
    try DrillID.allCases.map { id in try session(id, catalog: catalog, at: date) }
  }

  private static func session(_ id: DrillID, catalog: [DrillID: DrillDefinition], at date: Date,
                              zero: Bool = false) throws -> DrillSession {
    let input: DrillInput = switch id {
    case .sprint10: .sprint(times: zero ? [1.92, 1.92, 1.92] : [1.70, 1.75, 1.80], method: .handTimed)
    case .sprint20: .sprint(times: zero ? [3.70, 3.70, 3.70] : [3.00, 3.05, 3.10], method: .handTimed)
    case .juggling: .juggling(touches: zero ? 20 : 100)
    case .coneSlalom:
      .slalom(trials: [
        .init(seconds: zero ? 10.5 : 8.0, coneTouches: 0),
        .init(seconds: zero ? 10.5 : 8.2, coneTouches: 0),
      ])
    case .weakFootSlalom:
      .slalom(trials: [
        .init(seconds: zero ? 13 : 8.0, coneTouches: 0),
        .init(seconds: zero ? 13 : 8.2, coneTouches: 0),
      ])
    case .firstTouch: .firstTouch(left: zero ? 5 : 8, right: zero ? 5 : 8)
    case .longPass: .longPass(points: Array(repeating: zero ? 0 : 8, count: 10))
    case .mile: .mile(minutes: zero ? 10 : 6, seconds: 0)
    case .wallPassing, .weakFootWallPassing: .hits(count: zero ? 0 : 16)
    case .targetShooting: .hits(count: zero ? 0 : 7)
    }
    return try DrillSession(drill: catalog[id]!, performedAt: date, input: input)
  }

  private static func date(_ timestamp: String) -> Date {
    ISO8601DateFormatter().date(from: timestamp)!
  }
}
