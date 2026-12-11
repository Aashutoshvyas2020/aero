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
      archive = try store.exportData()
    }
    let restored = try AeroStore(directory: destination, catalog: catalog)
    try restored.importData(archive)
    try restored.importData(archive)
    precondition(restored.profile?.name == "Aero Tester" && restored.sessions.map(\.id) == [id])
    var edited = try JSONSerialization.jsonObject(with: archive) as! [String: Any]
    var rows = edited["sessions"] as! [[String: Any]]
    let original = rows[0]
    rows[0]["result"] = 99
    edited["sessions"] = rows
    let tampered = try JSONSerialization.data(withJSONObject: edited)
    edited["sessions"] = [original, original]
    let duplicate = try JSONSerialization.data(withJSONObject: edited)
    for invalid in [Data("{}".utf8), Data("{\"version\":2}".utf8), tampered, duplicate] {
      do {
        try restored.importData(invalid)
        fatalError("Accepted an invalid backup")
      } catch {}
      precondition(restored.profile?.name == "Aero Tester" && restored.sessions.first?.result == 2.04)
    }
    try restored.deleteSession(id: id)
    precondition(restored.sessions.isEmpty && restored.profile != nil)
    try restored.importData(archive)
    try restored.erase()
    let afterErase = try AeroStore(directory: destination, catalog: catalog)
    precondition(afterErase.profile == nil && afterErase.sessions.isEmpty)
    print("AeroStore: backup exclusion, relaunch, raw trials, edits, restore, repeated restore, invalid archives, delete, erase passed")
  }
}
