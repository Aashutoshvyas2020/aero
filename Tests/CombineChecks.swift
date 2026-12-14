import Foundation

@main
struct CombineChecks {
  static func main() throws {
    let path = CommandLine.arguments.dropFirst().first ?? "App/Resources/Catalog/drills.json"
    let definitions = try DrillDefinition.loadCatalog(from: URL(fileURLWithPath: path))
    let catalog = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
    let profile = PlayerProfile(name: "Test", birthMonth: 2, birthYear: 2008, position: .centralMidfielder)
    let baselineDate = Date(timeIntervalSince1970: 1_780_000_000)
    let baseline = try result(id: UUID(), date: baselineDate, method: .handTimed,
                              profile: profile, catalog: catalog)

    precondition(baseline.isValid(catalog: catalog), "A complete combine snapshot validates against its drill catalog")
    precondition(baseline.results.map(\.drillID) == DrillID.allCases, "Snapshot preserves all 11 raw drill results")
    precondition(baseline.attributes.count == Attribute.allCases.count, "Snapshot stores every measured skill")
    precondition(baseline.positions.count == PositionRole.allCases.count, "Snapshot stores every position fit")
    precondition(baseline.positions[baseline.overallRole] == baseline.overall, "Overall rating matches its position fit")
    precondition(baseline.results.allSatisfy { $0.combineID == baseline.id },
                 "Raw results stay scoped to their own combine")

    var ordinarySessions = baseline.results
    ordinarySessions[0] = try DrillSession(id: UUID(), drill: catalog[ordinarySessions[0].drillID]!,
                                           performedAt: ordinarySessions[0].performedAt,
                                           input: ordinarySessions[0].input)
    reject("Ordinary sessions cannot enter a combine snapshot") {
      _ = try CombineResult(id: baseline.id, date: baseline.date, results: ordinarySessions,
                            expectedSessionIDs: baseline.results.map(\.id), profile: profile, catalog: catalog)
    }

    var legacySession = try JSONSerialization.jsonObject(with: JSONEncoder().encode(baseline.results[0])) as! [String: Any]
    legacySession.removeValue(forKey: "combineID")
    let decodedLegacy = try JSONDecoder().decode(DrillSession.self, from: JSONSerialization.data(withJSONObject: legacySession))
    precondition(decodedLegacy.combineID == nil && decodedLegacy.result == baseline.results[0].result)


    let followUp = try result(id: UUID(), date: baselineDate.addingTimeInterval(30 * 86_400), method: .handTimed,
                              profile: profile, catalog: catalog, improvement: 1)
    precondition(followUp.isCompatible(with: baseline), "Matching model, protocols, and sprint timing allow comparison")
    let changedTiming = try result(id: UUID(), date: baselineDate.addingTimeInterval(30 * 86_400), method: .electronic,
                                  profile: profile, catalog: catalog)
    precondition(!changedTiming.isCompatible(with: baseline), "Hand and electronic sprint results cannot be compared")
    let videoTiming = try result(id: UUID(), date: baselineDate.addingTimeInterval(30 * 86_400), method: .video,
                                 profile: profile, catalog: catalog)
    precondition(!videoTiming.isCompatible(with: baseline), "Video and hand-timed sprint results cannot be compared")
    let third = try result(id: UUID(), date: baselineDate.addingTimeInterval(60 * 86_400), method: .handTimed,
                           profile: profile, catalog: catalog)
    precondition(third.baseline(in: [third, changedTiming, followUp, baseline]) == baseline)

    var changedCatalog = catalog
    let drill = catalog[.juggling]!
    changedCatalog[.juggling] = DrillDefinition(id: drill.id, title: drill.title, attribute: drill.attribute,
      equipment: drill.equipment, instructions: drill.instructions, unit: drill.unit,
      protocolVersion: drill.protocolVersion + 1, lowerIsBetter: drill.lowerIsBetter)
    precondition(!baseline.isValid(catalog: changedCatalog), "Changed drill protocols invalidate stale snapshots")

    var malformed = try JSONSerialization.jsonObject(with: JSONEncoder().encode(baseline)) as! [String: Any]
    var rawResults = malformed["results"] as! [[String: Any]]
    rawResults[0]["result"] = 99.0
    malformed["results"] = rawResults
    let inconsistent = try JSONDecoder().decode(CombineResult.self, from: JSONSerialization.data(withJSONObject: malformed))
    precondition(!inconsistent.isValid(catalog: catalog), "Changed summary values cannot disagree with raw trials")

    let oldStepID = UUID()
    let oldRunData = Data("{\"id\":\"\(UUID().uuidString)\",\"target\":null,\"steps\":[{\"id\":\"\(oldStepID)\",\"drill\":\"juggling\"}],\"rest\":null}".utf8)
    let oldRun = try JSONDecoder().decode(TrainingRun.self, from: oldRunData)
    precondition(!oldRun.isCombine && oldRun.steps.count == 1 && oldRun.steps[0].times.isEmpty,
                 "Previously saved ordinary runs resume when newer step fields are absent")
    let combineRun = TrainingRun(combineID: UUID(), timingMethod: .handTimed)
    precondition(combineRun.isCombine && combineRun.steps.map(\.drill) == DrillID.allCases,
                 "Combine runs always use the full canonical drill sequence")
    precondition(combineRun.steps.first(where: { $0.drill == .sprint10 })?.trials == 3,
                 "Sprint attempts retain their standard trial limit")
    var partialVideoRun = TrainingRun(combineID: UUID(), timingMethod: .video)
    let slalomIndex = partialVideoRun.steps.firstIndex { $0.drill == .coneSlalom }!
    partialVideoRun.steps[slalomIndex].videoSeries = VisionSeries(
      times: [10.25], penalties: [1], recovery: RecoveryClock(duration: 120, at: baselineDate))
    let resumedVideoRun = try JSONDecoder().decode(TrainingRun.self, from: JSONEncoder().encode(partialVideoRun))
    precondition(resumedVideoRun == partialVideoRun
                 && resumedVideoRun.steps[slalomIndex].videoSeries?.recovery?.remaining(at: baselineDate.addingTimeInterval(30)) == 90,
                 "Partial camera runs and their recovery clock survive resume")

    print("Combine checks passed.")
  }

  private static func result(
    id: UUID,
    date: Date,
    method: TimingMethod,
    profile: PlayerProfile,
    catalog: [DrillID: DrillDefinition],
    improvement: Int = 0
  ) throws -> CombineResult {
    let inputs: [DrillID: DrillInput] = [
      .sprint10: .sprint(times: [1.90 - Double(improvement) / 100, 1.92, 1.95], method: method),
      .sprint20: .sprint(times: [3.30 - Double(improvement) / 100, 3.35, 3.40], method: method),
      .juggling: .juggling(touches: 50 + improvement),
      .coneSlalom: .slalom(trials: [.init(seconds: 10, coneTouches: 1), .init(seconds: 10.2, coneTouches: 0)]),
      .firstTouch: .firstTouch(left: 8 + improvement, right: 7),
      .longPass: .longPass(points: [8, 4, 2, 0, 8, 4, 2, 0, 8, 4]),
      .mile: .mile(minutes: 6, seconds: 40 - Double(improvement)),
      .wallPassing: .hits(count: 18 + improvement),
      .targetShooting: .hits(count: 8 + improvement),
      .weakFootSlalom: .slalom(trials: [.init(seconds: 12, coneTouches: 1), .init(seconds: 12.2, coneTouches: 0)]),
      .weakFootWallPassing: .hits(count: 17 + improvement),
    ]
    let sessions = try DrillID.allCases.enumerated().map { index, drill in
      try DrillSession(id: UUID(), drill: catalog[drill]!,
                       performedAt: date.addingTimeInterval(Double(index - 11)), input: inputs[drill]!, combineID: id)
    }
    return try CombineResult(id: id, date: date, results: sessions, expectedSessionIDs: sessions.map(\.id),
                             profile: profile, catalog: catalog)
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
