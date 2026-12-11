import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class AeroStore {
  private(set) var profile: PlayerProfile?
  private(set) var sessions: [DrillSession]

  @ObservationIgnored private let container: ModelContainer
  @ObservationIgnored private let context: ModelContext
  @ObservationIgnored private let catalog: [DrillID: DrillDefinition]
  @ObservationIgnored private var storedProfile: StoredProfile?
  @ObservationIgnored private var storedSessions: [UUID: StoredSession]

  init(directory: URL? = nil, catalog definitions: [DrillDefinition] = DrillDefinition.catalog) throws {
    let fileManager = FileManager.default
    var location = try directory ?? fileManager.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appending(path: "Aero", directoryHint: .isDirectory)
    try fileManager.createDirectory(at: location, withIntermediateDirectories: true)
    var resourceValues = URLResourceValues()
    resourceValues.isExcludedFromBackup = true
    try location.setResourceValues(resourceValues)

    let schema = Schema(versionedSchema: AeroSchemaV1.self)
    let configuration = ModelConfiguration(
      "Aero", schema: schema, url: location.appending(path: "training.store"), cloudKitDatabase: .none
    )
    let container = try ModelContainer(for: schema, configurations: [configuration])
    let context = container.mainContext
    context.autosaveEnabled = false
    let catalog = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
    let players = try context.fetch(FetchDescriptor<StoredProfile>())
    let records = try context.fetch(FetchDescriptor<StoredSession>(sortBy: [SortDescriptor(\.performedAt, order: .reverse)]))
    guard players.count <= 1, !players.isEmpty || records.isEmpty else { throw AeroDataError.invalidArchive }

    self.container = container
    self.context = context
    self.catalog = catalog
    storedProfile = players.first
    profile = try players.first?.profile
    storedSessions = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
    sessions = try records.map { record in
      guard let drillID = DrillID(rawValue: record.drillID), let drill = catalog[drillID] else {
        throw AeroDataError.invalidArchive
      }
      return try record.session(for: drill)
    }
  }

  func saveProfile(_ player: PlayerProfile) throws {
    let player = try player.validated()
    let record = try StoredProfile(player)
    try commit {
      if let storedProfile { context.delete(storedProfile) }
      context.insert(record)
    }
    storedProfile = record
    profile = player
  }

  func saveSession(_ session: DrillSession) throws {
    guard profile != nil, let drill = catalog[session.drillID] else { throw AeroDataError.invalidArchive }
    try session.validate(against: drill)
    let payload = try JSONEncoder().encode(session.input)
    let existing = storedSessions[session.id]
    let record = existing ?? StoredSession(session, payload: payload)
    try commit {
      if existing == nil {
        context.insert(record)
      } else {
        record.update(session, payload: payload)
      }
    }
    storedSessions[session.id] = record
    sessions.removeAll { $0.id == session.id }
    let index = sessions.firstIndex { $0.performedAt < session.performedAt } ?? sessions.endIndex
    sessions.insert(session, at: index)
  }

  func deleteSession(id: UUID) throws {
    guard let record = storedSessions[id] else { return }
    try commit { context.delete(record) }
    storedSessions.removeValue(forKey: id)
    sessions.removeAll { $0.id == id }
  }

  func erase() throws {
    try replaceRecords(with: nil, sessions: [])
  }

  func exportData() throws -> Data {
    guard let profile else { throw AeroDataError.noProfile }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(AeroArchive(profile: profile, sessions: sessions))
  }

  func importData(_ data: Data) throws {
    let archive: AeroArchive
    do {
      archive = try JSONDecoder().decode(AeroArchive.self, from: data)
    } catch let error as AeroDataError {
      throw error
    } catch {
      throw AeroDataError.invalidArchive
    }
    let profile = try archive.profile.validated()
    var ids: Set<UUID> = []
    for session in archive.sessions {
      guard ids.insert(session.id).inserted, let drill = catalog[session.drillID] else {
        throw AeroDataError.invalidArchive
      }
      try session.validate(against: drill)
    }
    try replaceRecords(with: profile, sessions: archive.sessions.sorted { $0.performedAt > $1.performedAt })
  }

  private func replaceRecords(with player: PlayerProfile?, sessions newSessions: [DrillSession]) throws {
    let newProfile = try player.map(StoredProfile.init)
    let encoder = JSONEncoder()
    let newRecords = try newSessions.map { session in
      try StoredSession(session, payload: encoder.encode(session.input))
    }
    try commit {
      if let storedProfile { context.delete(storedProfile) }
      for record in storedSessions.values { context.delete(record) }
      if let newProfile { context.insert(newProfile) }
      for record in newRecords { context.insert(record) }
    }
    storedProfile = newProfile
    storedSessions = Dictionary(uniqueKeysWithValues: newRecords.map { ($0.id, $0) })
    profile = player
    sessions = newSessions
  }

  private func commit(_ update: () -> Void) throws {
    update()
    do {
      try context.save()
    } catch {
      context.rollback()
      throw AeroDataError.saveFailed
    }
  }
}

private enum AeroSchemaV1: VersionedSchema {
  static var versionIdentifier: Schema.Version { .init(1, 0, 0) }
  static var models: [any PersistentModel.Type] { [StoredProfile.self, StoredSession.self] }
}

@Model
private final class StoredProfile {
  var payload: Data

  init(_ profile: PlayerProfile) throws {
    payload = try JSONEncoder().encode(profile)
  }

  var profile: PlayerProfile {
    get throws { try JSONDecoder().decode(PlayerProfile.self, from: payload) }
  }
}

@Model
private final class StoredSession {
  var id: UUID
  var drillID: String
  var performedAt: Date
  var result: Double
  var protocolVersion: Int
  var notes: String
  var payload: Data

  init(_ session: DrillSession, payload: Data) {
    id = session.id
    drillID = session.drillID.rawValue
    performedAt = session.performedAt
    result = session.result
    protocolVersion = session.protocolVersion
    notes = session.notes
    self.payload = payload
  }

  func update(_ session: DrillSession, payload: Data) {
    drillID = session.drillID.rawValue
    performedAt = session.performedAt
    result = session.result
    protocolVersion = session.protocolVersion
    notes = session.notes
    self.payload = payload
  }

  func session(for drill: DrillDefinition) throws -> DrillSession {
    let input = try JSONDecoder().decode(DrillInput.self, from: payload)
    let session = try DrillSession(id: id, drill: drill, performedAt: performedAt, input: input, notes: notes)
    guard session.protocolVersion == protocolVersion, session.result == result else {
      throw AeroDataError.invalidArchive
    }
    return session
  }
}

private struct AeroArchive: Codable {
  private enum CodingKeys: String, CodingKey { case version, profile, sessions }
  let version: Int
  let profile: PlayerProfile
  let sessions: [DrillSession]

  init(profile: PlayerProfile, sessions: [DrillSession]) {
    version = 1
    self.profile = profile
    self.sessions = sessions
  }

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    version = try values.decode(Int.self, forKey: .version)
    guard version == 1 else { throw AeroDataError.unsupportedVersion }
    profile = try values.decode(PlayerProfile.self, forKey: .profile)
    sessions = try values.decode([DrillSession].self, forKey: .sessions)
  }
}

private enum AeroDataError: LocalizedError {
  case invalidArchive, unsupportedVersion, noProfile, saveFailed

  var errorDescription: String? {
    switch self {
    case .invalidArchive: "This isn’t a valid Aero backup. Your current data hasn’t changed."
    case .unsupportedVersion: "This backup uses a format this version of Aero can’t open."
    case .noProfile: "Create a player profile before exporting your data."
    case .saveFailed: "Aero couldn’t save your changes. Your previous records are still on this device."
    }
  }
}
