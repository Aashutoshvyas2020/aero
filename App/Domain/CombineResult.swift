import Foundation

struct CombineResult: Identifiable, Codable, Equatable, Sendable {
  let id: UUID
  let date: Date
  let results: [DrillSession]
  let model: RatingVersion
  let protocolVersions: [DrillID: Int]
  let assessmentAge: Int
  let referenceOnly: Bool
  let attributes: [Attribute: Int]
  let positions: [PositionRole: Int]
  let position: PlayingPosition?
  let overallRole: PositionRole
  let overall: Int

  init(
    id: UUID,
    date: Date,
    results sessions: [DrillSession],
    expectedSessionIDs: [UUID],
    profile: PlayerProfile,
    catalog: [DrillID: DrillDefinition]
  ) throws {
    guard date.timeIntervalSinceReferenceDate.isFinite,
          let age = profile.age(on: date),
          sessions.count == DrillID.allCases.count,
          Set(sessions.map(\.drillID)) == Set(DrillID.allCases),
          Set(sessions.map(\.id)).count == sessions.count,
          Set(expectedSessionIDs).count == expectedSessionIDs.count,
          Set(sessions.map(\.id)) == Set(expectedSessionIDs),
          !sessions.contains(where: { $0.id == id }),
          sessions.allSatisfy({ $0.combineID == id }),
          Self.sprintMethods(in: sessions).count == 1,
          sessions.allSatisfy({ session in
            guard let drill = catalog[session.drillID], session.performedAt <= date else { return false }
            return (try? session.validate(against: drill)) != nil
          }),
          let assessment = Self.assess(sessions: sessions, position: profile.position) else {
      throw ValidationError.invalidResults
    }

    self.id = id
    self.date = date
    results = DrillID.allCases.compactMap { drill in sessions.first { $0.drillID == drill } }
    model = RatingConfiguration.observed.version
    protocolVersions = Dictionary(uniqueKeysWithValues: DrillID.allCases.map { ($0, catalog[$0]!.protocolVersion) })
    assessmentAge = age
    referenceOnly = !model.benchmarkAges.contains(age)
    attributes = assessment.attributes
    positions = assessment.positions
    position = profile.position
    overallRole = assessment.overallRole
    overall = assessment.overall
  }

  func isValid(catalog: [DrillID: DrillDefinition]) -> Bool {
    let versionParts = [model.model, model.benchmark, model.ageGroupMapping, model.membership,
                        model.weights, model.algorithm, model.observedProfileGroup, model.source, model.sourceDate]
    guard date.timeIntervalSinceReferenceDate.isFinite,
          versionParts.allSatisfy({ !$0.isEmpty && $0.count <= 256 }),
          model.benchmarkAges.lowerBound >= 0,
          model.benchmarkAges.upperBound <= 100,
          model.benchmarkAges.lowerBound <= model.benchmarkAges.upperBound,
          assessmentAge >= 0,
          referenceOnly == !model.benchmarkAges.contains(assessmentAge),
          protocolVersions == Dictionary(uniqueKeysWithValues: DrillID.allCases.compactMap { id in
            catalog[id].map { (id, $0.protocolVersion) }
          }),
          results.count == DrillID.allCases.count,
          results.map(\.drillID) == DrillID.allCases,
          Set(results.map(\.id)).count == results.count,
          !results.contains(where: { $0.id == id }),
          results.allSatisfy({ $0.combineID == id }),
          Self.sprintMethods(in: results).count == 1,
          results.allSatisfy({ session in
            guard let drill = catalog[session.drillID], session.performedAt <= date else { return false }
            return (try? session.validate(against: drill)) != nil
          }),
          attributes.keys.count == Attribute.allCases.count,
          Set(attributes.keys) == Set(Attribute.allCases),
          attributes.values.allSatisfy({ (0...99).contains($0) }),
          positions.keys.count == PositionRole.allCases.count,
          Set(positions.keys) == Set(PositionRole.allCases),
          positions.values.allSatisfy({ (0...99).contains($0) }),
          positions[overallRole] == overall,
          (0...99).contains(overall) else { return false }

    guard model == RatingConfiguration.observed.version else { return true }
    guard let expected = Self.assess(sessions: results, position: position) else { return false }
    return attributes == expected.attributes && positions == expected.positions
      && overallRole == expected.overallRole && overall == expected.overall
  }

  func baseline(in history: [CombineResult]) -> CombineResult? {
    let earlier = history.lazy.filter { $0.date < date && $0.id != id }
    return earlier.filter { isCompatible(with: $0) }.min { $0.date < $1.date }
      ?? earlier.max { $0.date < $1.date }
  }

  func isCompatible(with previous: CombineResult) -> Bool {
    guard model == previous.model,
          protocolVersions == previous.protocolVersions,
          referenceOnly == previous.referenceOnly else { return false }
    return [DrillID.sprint10, .sprint20].allSatisfy { id in
      results.first { $0.drillID == id }?.timingMethod == previous.results.first { $0.drillID == id }?.timingMethod
    }
  }

  private static func sprintMethods(in sessions: [DrillSession]) -> Set<TimingMethod> {
    Set(sessions.compactMap { session in
      guard session.drillID == .sprint10 || session.drillID == .sprint20 else { return nil }
      return session.timingMethod
    })
  }

  private static func assess(sessions: [DrillSession], position: PlayingPosition?) -> Assessment? {
    let records = Dictionary(uniqueKeysWithValues: sessions.map {
      ($0.drillID, AeroRating.Record(best: $0.result, latest: $0.result, date: $0.performedAt))
    })
    let rating = RatingEngine.calculate(personalBests: AeroRating.scoringInputs(records), position: position)
    guard rating.isComplete else { return nil }
    let attributes = rating.attributes.compactMapValues { $0.measured?.displayed }
    let configuration = RatingConfiguration.observed
    let positions = Dictionary(uniqueKeysWithValues: PositionRole.allCases.compactMap { role in
      configuration.positionWeights[role.positions[0]]?.score(rating.attributes).map { (role, $0.displayed) }
    })
    guard Set(attributes.keys) == Set(Attribute.allCases),
          Set(positions.keys) == Set(PositionRole.allCases),
          let overallRole = position?.role ?? PositionRole.allCases.max(by: {
            positions[$0, default: 0] < positions[$1, default: 0]
          }),
          let overall = positions[overallRole] else { return nil }
    return Assessment(attributes: attributes, positions: positions, overallRole: overallRole, overall: overall)
  }

  private struct Assessment {
    let attributes: [Attribute: Int]
    let positions: [PositionRole: Int]
    let overallRole: PositionRole
    let overall: Int
  }

  private enum ValidationError: Error {
    case invalidResults
  }
}
