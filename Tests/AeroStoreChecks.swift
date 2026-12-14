import Foundation

@main
struct AeroStoreChecks {
  @MainActor
  static func main() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "aero-store-\(UUID())", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appending(path: "source", directoryHint: .isDirectory)
    let destination = root.appending(path: "destination", directoryHint: .isDirectory)
    let catalogURL = URL(fileURLWithPath: CommandLine.arguments[1])
    let catalog = try JSONDecoder().decode([DrillDefinition].self, from: Data(contentsOf: catalogURL))
    guard let sprint = catalog.first(where: { $0.id == .sprint10 }) else { fatalError("Missing sprint") }
    let id = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let input = DrillInput.sprint(times: [2.14, 2.08, 2.09], method: .electronic)
    let revised = DrillInput.sprint(times: [2.04, 2.11, 2.08], method: .electronic)

    do {
      let store = try AeroStore(directory: source, catalog: catalog)
      try store.saveProfile(PlayerProfile(name: "  Aero Tester  ", birthMonth: 1, birthYear: 2000))
      try store.saveSession(DrillSession(id: id, drill: sprint, performedAt: date, input: input, notes: "Dry track"))
      let protection = try source.resourceValues(forKeys: [.isExcludedFromBackupKey])
      precondition(protection.isExcludedFromBackup == true, "The training database directory must not be backed up")
    }
    let archive: Data
    do {
      let store = try AeroStore(directory: source, catalog: catalog)
      precondition(store.profile?.name == "Aero Tester")
      precondition(store.sessions.first?.result == 2.08 && store.sessions.first?.notes == "Dry track")
      guard case .sprint(let times, let method) = store.sessions.first?.input else { fatalError("Lost raw trials") }
      precondition(times == [2.14, 2.08, 2.09] && method == .electronic)
      try store.saveSession(DrillSession(id: id, drill: sprint, performedAt: date, input: revised))
      precondition(store.sessions.count == 1 && store.sessions.first?.result == 2.04)
      precondition(store.history.count == 1 && store.history.first?.attributes[.speed] == 0)
      precondition(store.history.first?.positions.isEmpty == true)
      archive = try store.exportData()
    }
    let restored = try AeroStore(directory: destination, catalog: catalog)
    try restored.importData(archive)
    try restored.importData(archive)
    precondition(restored.profile?.name == "Aero Tester" && restored.sessions.map(\.id) == [id])
    var edited = try JSONSerialization.jsonObject(with: archive) as! [String: Any]
    let corrected = restored.history
    var legacy = edited
    legacy["version"] = 1
    legacy.removeValue(forKey: "history")
    try restored.importData(JSONSerialization.data(withJSONObject: legacy))
    precondition(restored.history == corrected && restored.sessions.first?.input == revised, "Lost legacy trials or coverage")
    var historical = edited
    var points = historical["history"] as! [[String: Any]]
    points[0].removeValue(forKey: "timingMethod")
    points[0]["version"] = "0.9"
    historical["history"] = points
    try restored.importData(JSONSerialization.data(withJSONObject: historical))
    precondition(restored.history.first?.timingMethod == nil, "Legacy snapshots without timing scope must remain readable")
    var correctedBirthDate = restored.profile!
    correctedBirthDate.birthMonth = 2
    try restored.saveProfile(correctedBirthDate)
    precondition(restored.history.last?.version == "0.9", "A profile correction cannot replace an older rating model")
    let followUp = try DrillSession(drill: sprint, performedAt: date.addingTimeInterval(10),
                                    input: .sprint(times: [1.58, 1.6, 1.7], method: .electronic))
    try restored.saveSession(followUp)
    precondition(restored.history.last?.version == "0.9" && restored.history.first?.attributes[.speed] == 99)
    let reopened = try AeroStore(directory: destination, catalog: catalog)
    precondition(reopened.history == restored.history, "Reopening must not rescore a historical model")
    try restored.importData(archive)
    points[0]["coverage"] = -1
    historical["history"] = points
    let invalidHistory = try JSONSerialization.data(withJSONObject: historical)
    var rows = edited["sessions"] as! [[String: Any]]
    let original = rows[0]
    rows[0]["result"] = 99
    edited["sessions"] = rows
    let tampered = try JSONSerialization.data(withJSONObject: edited)
    edited["sessions"] = [original, original]
    let duplicate = try JSONSerialization.data(withJSONObject: edited)
    for invalid in [Data("{}".utf8), Data("{\"version\":9}".utf8), invalidHistory, tampered, duplicate] {
      do {
        try restored.importData(invalid)
        fatalError("Accepted an invalid backup")
      } catch {}
      precondition(restored.profile?.name == "Aero Tester" && restored.sessions.first?.result == 2.04)
      precondition(restored.history == corrected)
    }
    try restored.deleteSession(id: id)
    precondition(restored.sessions.isEmpty && restored.profile != nil && restored.history.isEmpty)
    try restored.importData(archive)
    let inputs: [DrillID: DrillInput] = [
      .sprint20: .sprint(times: [3.3, 3.4, 3.5], method: .electronic),
      .juggling: .juggling(touches: 50),
      .firstTouch: .firstTouch(left: 6, right: 7),
      .longPass: .longPass(points: Array(repeating: 4, count: 10)),
      .targetShooting: .hits(count: 5), .wallPassing: .hits(count: 15), .weakFootWallPassing: .hits(count: 14),
      .mile: .mile(minutes: 6, seconds: 5)
    ]
    for (offset, drill) in catalog.enumerated() where drill.id != .sprint10 {
      let trial = SlalomTrial(seconds: 8.2, coneTouches: 0)
      let other = try DrillSession(drill: drill, performedAt: date.addingTimeInterval(Double(offset + 20)),
                                   input: inputs[drill.id] ?? .slalom(trials: [trial, trial]))
      try restored.saveSession(other)
    }
    let baseline = restored.history[0].positions
    precondition(baseline.count == PositionRole.allCases.count && restored.history[1].positions.isEmpty)
    try restored.saveSession(followUp)
    let improved = restored.history[0].positions
    precondition(improved[.winger]! > baseline[.winger]!, "Backdated PB must update subsequent positions")
    let beforeSwitch = restored.history
    var profile = restored.profile!
    profile.position = .rightMidfielder
    profile.aspiration = PlayerArchetype.allCases.first
    profile.weekly = PracticeGoal(current: [2, 4, 6], daysPerWeek: 3, firstWeekday: 2).preferences
    let combineID = UUID()
    let byID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
    let attempts = try restored.sessions.filter { $0.id != id }.map {
      try DrillSession(id: $0.id, drill: byID[$0.drillID]!, performedAt: $0.performedAt,
                       input: $0.input, combineID: combineID)
    }
    for attempt in attempts { try restored.saveSession(attempt) }
    let combine = try CombineResult(
      id: combineID, date: date.addingTimeInterval(100), results: attempts,
      expectedSessionIDs: attempts.map(\.id), profile: profile, catalog: byID
    )
    profile.combines = [combine]
    try restored.saveProfile(profile)
    precondition(restored.history == beforeSwitch, "Profile position changes cannot rewrite history")
    let fullBackup = try restored.exportData()
    try restored.importData(fullBackup)
    precondition(restored.history == beforeSwitch && restored.profile == profile)
    let relaunch = try AeroStore(directory: destination, catalog: catalog)
    precondition(relaunch.profile?.weekly?.weekdays == [2, 4, 6] && relaunch.profile?.aspiration != nil)
    precondition(relaunch.sessions.filter { $0.combineID == combineID } == attempts)
    var badPreferences = profile
    badPreferences.weekly?.weekdays = [8]
    var badBackup = try JSONSerialization.jsonObject(with: fullBackup) as! [String: Any]
    badBackup["profile"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(badPreferences))
    do {
      try restored.importData(JSONSerialization.data(withJSONObject: badBackup))
      fatalError("Accepted a schedule with an impossible weekday")
    } catch {}
    precondition(restored.profile == profile && restored.history == beforeSwitch)
    try restored.deleteSession(id: followUp.id)
    precondition(restored.history[0].positions == baseline, "Deleted PB must not affect later ratings")
    let frozen = try AeroStore(directory: destination, catalog: catalog)
    precondition(frozen.profile?.combines == [combine] && frozen.history[0].positions == baseline,
                 "Deleting a training result cannot rewrite a finished assessment")
    var duplicateCombine = profile
    duplicateCombine.combines = [combine, combine]
    do {
      try restored.saveProfile(duplicateCombine)
      fatalError("Accepted two copies of the same assessment")
    } catch {}
    precondition(restored.profile == profile)
    try restored.erase()
    let afterErase = try AeroStore(directory: destination, catalog: catalog)
    precondition(afterErase.profile == nil && afterErase.sessions.isEmpty && afterErase.history.isEmpty)
    print("AeroStore: backup exclusion, relaunch, raw trials, edits, restore, repeated restore, invalid archives, delete, erase passed")
  }
}
