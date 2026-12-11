import Foundation

@main
struct DrillDomainChecks {
  private let catalog: [DrillID: DrillDefinition]

  static func main() throws {
    let path = CommandLine.arguments.dropFirst().first ?? "App/Resources/Catalog/drills.json"
    let url = URL(fileURLWithPath: path)
    let drills = try DrillDefinition.loadCatalog(from: url)
    let checks = Self(catalog: Dictionary(uniqueKeysWithValues: drills.map { ($0.id, $0) }))
    try checks.checkCalculations()
    checks.checkInvalidInputs()
    try checks.checkBests()
    try checks.checkImportedSessions()
    try checkBadCatalogs(at: url)
    try checkProfile()
    print("Drill domain checks passed.")
  }

  private func drill(_ id: DrillID) -> DrillDefinition { catalog[id]! }

  private func session(_ id: DrillID, _ input: DrillInput, at offset: TimeInterval = 0) throws -> DrillSession {
    try DrillSession(drill: drill(id), performedAt: Date(timeIntervalSince1970: 1_700_000_000 + offset), input: input, notes: "Field test")
  }

  private func checkCalculations() throws {
    let cases: [(DrillID, DrillInput, Double)] = [
      (.sprint10, .sprint(times: [1.93, 1.846, 1.88], method: .handTimed), 1.85),
      (.sprint20, .sprint(times: [3.59, 3.39, 3.47], method: .electronic), 3.39),
      (.juggling, .juggling(touches: 42), 42),
      (.coneSlalom, .slalom(trials: [.init(seconds: 10, coneTouches: 2), .init(seconds: 10.25, coneTouches: 0)]), 10.25),
      (.firstTouch, .firstTouch(left: 8, right: 6), 6),
      (.longPass, .longPass(points: [8, 4, 2, 0, 8, 8, 4, 2, 2, 0]), 38),
      (.mile, .mile(minutes: 6, seconds: 42.5), 402.5),
      (.wallPassing, .hits(count: 20), 20),
      (.targetShooting, .hits(count: 10), 10),
      (.weakFootSlalom, .slalom(trials: [.init(seconds: 10, coneTouches: 7), .init(seconds: 12, coneTouches: 0)]), 11.75),
      (.weakFootWallPassing, .hits(count: 19), 19),
    ]
    for (id, input, expected) in cases {
      let attempt = try session(id, input)
      precondition(attempt.result == expected, "Incorrect result for \(id)")
      try attempt.validate(against: drill(id))
    }
  }

  private func checkInvalidInputs() {
    let cases: [(DrillID, DrillInput)] = [
      (.sprint10, .sprint(times: [2, 2.1], method: .handTimed)),
      (.sprint20, .sprint(times: [3, 3.1, 3.2, 3.3], method: .electronic)),
      (.sprint10, .sprint(times: [0, 2, 2.1], method: .handTimed)),
      (.sprint20, .sprint(times: [3, .infinity, 3.1], method: .electronic)),
      (.coneSlalom, .slalom(trials: [.init(seconds: 10, coneTouches: 2)])),
      (.coneSlalom, .slalom(trials: [.init(seconds: 10, coneTouches: 0), .init(seconds: 11, coneTouches: -1)])),
      (.weakFootSlalom, .slalom(trials: [.init(seconds: .nan, coneTouches: 0), .init(seconds: 11, coneTouches: 0)])),
      (.juggling, .juggling(touches: -1)),
      (.firstTouch, .firstTouch(left: 11, right: 0)),
      (.firstTouch, .firstTouch(left: 10, right: -1)),
      (.longPass, .longPass(points: Array(repeating: 8, count: 9))),
      (.longPass, .longPass(points: Array(repeating: 6, count: 10))),
      (.mile, .mile(minutes: -1, seconds: 55)),
      (.mile, .mile(minutes: 5, seconds: 60)),
      (.mile, .mile(minutes: 5, seconds: .nan)),
      (.mile, .mile(minutes: 0, seconds: 0)),
      (.wallPassing, .hits(count: 21)),
      (.weakFootWallPassing, .hits(count: -1)),
      (.targetShooting, .hits(count: 11)),
      (.targetShooting, .juggling(touches: 5)),
    ]
    for (id, input) in cases {
      reject("\(id): \(input)") { _ = try session(id, input) }
    }
  }

  private func checkBests() throws {
    let zero = try session(.firstTouch, .firstTouch(left: 8, right: 0))
    let better = try session(.firstTouch, .firstTouch(left: 5, right: 5), at: 1)
    let differentDrill = try session(.juggling, .juggling(touches: 40))
    let firstTouch = drill(.firstTouch)
    precondition(firstTouch.personalBest(in: [differentDrill]) == nil, "An unattempted drill has no best")
    precondition(zero.result == 0 && firstTouch.personalBest(in: [zero])?.id == zero.id, "Zero is a real result")
    precondition(firstTouch.personalBest(in: [better, zero, differentDrill])?.id == better.id, "Higher first-touch result wins")

    let handFast = try session(.sprint20, .sprint(times: [3.1, 3.3, 3.4], method: .handTimed))
    let electronicFast = try session(.sprint20, .sprint(times: [3.2, 3.3, 3.4], method: .electronic), at: 1)
    let handSlow = try session(.sprint20, .sprint(times: [3.5, 3.6, 3.7], method: .handTimed), at: 2)
    let electronicSlow = try session(.sprint20, .sprint(times: [3.4, 3.5, 3.6], method: .electronic), at: 3)
    let newerTie = try session(.sprint20, handFast.input, at: 2)
    let attempts = [handSlow, electronicSlow, handFast, electronicFast, newerTie]
    let sprint = drill(.sprint20)
    precondition(sprint.personalBest(in: attempts)?.id == electronicFast.id, "Default must use latest timing method")
    precondition(sprint.personalBest(in: attempts, timingMethod: .handTimed)?.id == newerTie.id, "Faster time wins; newest tied result wins")
    precondition(sprint.personalBest(in: [handFast], timingMethod: .electronic) == nil, "Do not mix timing methods")
  }

  private func checkImportedSessions() throws {
    let recorded = try session(.longPass, .longPass(points: Array(repeating: 8, count: 10)))
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let encoded = try encoder.encode(recorded)
    let decoded = try decoder.decode(DrillSession.self, from: encoded)
    precondition(decoded == recorded, "Session round-trip must keep raw trials, date and notes")
    try decoded.validate(against: drill(.longPass))

    func replacing(_ field: String, with replacement: Any) throws -> DrillSession {
      var json = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
      json[field] = replacement
      return try decoder.decode(DrillSession.self, from: JSONSerialization.data(withJSONObject: json))
    }
    let changedResult = try replacing("result", with: 79)
    let changedProtocol = try replacing("protocolVersion", with: recorded.protocolVersion + 1)
    let changedRaw = try encoder.encode(DrillInput.longPass(points: Array(repeating: 4, count: 10)))
    let changedInput = try replacing("input", with: JSONSerialization.jsonObject(with: changedRaw))
    let invalidRaw = try encoder.encode(DrillInput.longPass(points: [80]))
    let invalidInput = try replacing("input", with: JSONSerialization.jsonObject(with: invalidRaw))
    for bad in [changedResult, changedProtocol, changedInput, invalidInput] {
      reject("Tampered session \(bad)") { try bad.validate(against: drill(.longPass)) }
    }
  }

  private static func checkBadCatalogs(at url: URL) throws {
    let records = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
    var duplicate = records
    duplicate[1] = duplicate[0]
    var unknown = records
    unknown[0]["id"] = "unrecognizedDrill"
    var malformed = records
    malformed[0]["instructions"] = " "
    let invalidURL = FileManager.default.temporaryDirectory.appendingPathComponent("aero-catalog-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: invalidURL) }
    for invalid in [Array(records.dropLast()), duplicate, unknown, malformed] {
      try JSONSerialization.data(withJSONObject: invalid).write(to: invalidURL)
      reject("Invalid catalog") { _ = try DrillDefinition.loadCatalog(from: invalidURL) }
    }
  }

  private static func checkProfile() throws {
    let calendar = Calendar(identifier: .gregorian)
    let beforeCutoff = calendar.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 12))!
    let atCutoff = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
    let draft = PlayerProfile(name: "  Avery\n", birthMonth: 11, birthYear: 2012)
    let profile = try draft.validated(now: atCutoff)
    precondition(profile.age(on: beforeCutoff) == 13 && profile.age(on: atCutoff) == 14, "Age changes in birth month")
    precondition(profile.name == "Avery" && profile.gender == nil && profile.position == nil, "Normalize name without forcing optional fields")

    let newborn = PlayerProfile(name: "Avery", birthMonth: 11, birthYear: 2026)
    let validatedNewborn = try newborn.validated(now: atCutoff)
    precondition(validatedNewborn.age(on: atCutoff) == 0, "Zero age is valid without an eligibility cutoff")
    reject("Future birth month") { _ = try newborn.validated(now: beforeCutoff) }
    reject("Invalid birth month") { _ = try PlayerProfile(name: "Avery", birthMonth: 13, birthYear: 2012).validated(now: atCutoff) }
    reject("Invalid birth year") { _ = try PlayerProfile(name: "Avery", birthMonth: 11, birthYear: 0).validated(now: atCutoff) }
    reject("Blank player name") { _ = try PlayerProfile(name: " \n", birthMonth: 11, birthYear: 2012).validated(now: atCutoff) }
  }
}

private func reject(_ description: String, _ action: () throws -> Void) {
  do {
    try action()
  } catch {
    return
  }
  preconditionFailure("Expected rejection: \(description)")
}
