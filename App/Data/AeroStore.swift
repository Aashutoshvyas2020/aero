import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class AeroStore {
  private(set) var profile: PlayerProfile?
  private(set) var sessions: [DrillSession]
  private var ratings: [UUID: PositionRatingSnapshot] = [:]
  var history: [PositionRatingSnapshot] { sessions.compactMap { ratings[$0.id] } }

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
    var snapshots: [UUID: PositionRatingSnapshot] = [:]
    sessions = try records.map { record in
      guard let id = DrillID(rawValue: record.drillID), let drill = catalog[id] else {
        throw AeroDataError.invalidArchive
      }
      let (session, snapshot) = try record.decoded(for: drill)
      snapshots[record.id] = snapshot
      return session
    }.sorted(by: Self.newestFirst)
    ratings = snapshots
    if snapshots.count != sessions.count {
      // Backfill old input-only payloads once, without replacing the SwiftData schema.
      try apply(profile, sessions: sessions, keeping: snapshots)
    }
  }

  nonisolated private static func newestFirst(_ a: DrillSession, _ b: DrillSession) -> Bool {
    a.performedAt == b.performedAt ? a.id.uuidString > b.id.uuidString : a.performedAt > b.performedAt
  }

  private func validatedProfile(_ player: PlayerProfile) throws -> PlayerProfile {
    guard player.weekly?.isValid != false else { throw AeroDataError.invalidArchive }
    if let combines = player.combines {
      var ids: Set<UUID> = []
      for result in combines {
        guard ids.insert(result.id).inserted, result.isValid(catalog: catalog) else {
          throw AeroDataError.invalidArchive
        }
      }
    }
    return try player.validated()
  }

  func saveProfile(_ player: PlayerProfile) throws {
    let player = try validatedProfile(player)
    let sameBirthDate = profile?.birthMonth == player.birthMonth && profile?.birthYear == player.birthYear
    let keep = sameBirthDate ? ratings : ratings.filter { $0.value.version != RatingConfiguration.observed.version.model }
    try apply(player, sessions: sessions, keeping: keep)
  }

  func saveSession(_ session: DrillSession) throws {
    guard profile != nil, let drill = catalog[session.drillID] else { throw AeroDataError.invalidArchive }
    try session.validate(against: drill)
    let old = sessions.first { $0.id == session.id }
    var revised = sessions.filter { $0.id != session.id }
    let index = revised.firstIndex { Self.newestFirst(session, $0) } ?? revised.endIndex
    revised.insert(session, at: index)
    let cutoff = min(old?.performedAt ?? session.performedAt, session.performedAt)
    let notesOnly = old?.performedAt == session.performedAt && old?.drillID == session.drillID && old?.input == session.input
    let keep = notesOnly ? ratings : ratings.filter { $0.value.date < cutoff || ($0.key != session.id && $0.value.version != RatingConfiguration.observed.version.model) }
    try apply(profile, sessions: revised, keeping: keep)
  }

  func deleteSession(id: UUID) throws {
    guard let record = storedSessions[id] else { return }
    let keep = ratings.filter { $0.key != id && ($0.value.date < record.performedAt || $0.value.version != RatingConfiguration.observed.version.model) }
    try apply(profile, sessions: sessions.filter { $0.id != id }, keeping: keep)
  }

  func erase() throws {
    try apply(nil, sessions: [], keeping: [:])
  }

  func exportData() throws -> Data {
    guard let profile else { throw AeroDataError.noProfile }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(AeroArchive(profile: profile, sessions: sessions, history: history))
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
    let profile = try validatedProfile(archive.profile)
    var ids: Set<UUID> = []
    for session in archive.sessions {
      guard ids.insert(session.id).inserted, let drill = catalog[session.drillID] else {
        throw AeroDataError.invalidArchive
      }
      try session.validate(against: drill)
    }
    var saved: [UUID: PositionRatingSnapshot] = [:]
    if let history = archive.history {
      guard history.count == archive.sessions.count else { throw AeroDataError.invalidArchive }
      for (session, point) in zip(archive.sessions, history) {
        guard point.isValid(for: session) else { throw AeroDataError.invalidArchive }
        saved[session.id] = point
      }
    }
    try apply(profile, sessions: archive.sessions.sorted(by: Self.newestFirst), keeping: saved)
  }

  // Replay only changed points in chronological order. Commit inputs and their snapshots together.
  private func apply(_ player: PlayerProfile?, sessions revised: [DrillSession],
                     keeping saved: [UUID: PositionRatingSnapshot]) throws {
    var history = saved
    if let player, saved.count != revised.count {
      var ledger = AeroRating.Ledger(profile: player)
      for session in revised.reversed() {
        ledger.add(session)
        if history[session.id] == nil {
          let rating = ledger.assessment(asOf: session.performedAt)
          history[session.id] = PositionRatingSnapshot(session: session, rating: rating)
        }
      }
    }

    let encoder = JSONEncoder()
    let previous = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
    var records = storedSessions
    var newProfile = storedProfile
    do {
      if player != profile {
        if let storedProfile { context.delete(storedProfile) }
        newProfile = try player.map(StoredProfile.init)
        if let newProfile { context.insert(newProfile) }
      }
      for (id, record) in storedSessions where history[id] == nil {
        context.delete(record)
        records.removeValue(forKey: id)
      }
      for session in revised {
        let id = session.id
        guard previous[id] != session || ratings[id] != history[id] else { continue }
        let payload = try encoder.encode(SessionPayload(input: session.input, rating: history[id]!, combineID: session.combineID,
                                                       visionVersion: session.visionVersion))
        if let record = records[id] {
          record.update(session, payload: payload)
        } else {
          let record = StoredSession(session, payload: payload)
          context.insert(record)
          records[id] = record
        }
      }
      try context.save()
    } catch {
      context.rollback()
      throw AeroDataError.saveFailed
    }
    storedProfile = newProfile
    storedSessions = records
    profile = player
    sessions = revised
    ratings = history
  }
}

private struct SessionPayload: Codable {
  let input: DrillInput
  let rating: PositionRatingSnapshot
  let combineID: UUID?
  let visionVersion: Int?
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

  func decoded(for drill: DrillDefinition) throws -> (DrillSession, PositionRatingSnapshot?) {
    let decoder = JSONDecoder()
    let saved = try? decoder.decode(SessionPayload.self, from: payload)
    let input = try saved?.input ?? decoder.decode(DrillInput.self, from: payload)
    let session = try DrillSession(id: id, drill: drill, performedAt: performedAt, input: input, notes: notes,
                                   combineID: saved?.combineID, visionVersion: saved?.visionVersion)
    guard session.protocolVersion == protocolVersion, session.result == result,
          saved?.rating.isValid(for: session) != false else { throw AeroDataError.invalidArchive }
    return (session, saved?.rating)
  }
}

private struct AeroArchive: Codable {
  private enum CodingKeys: String, CodingKey { case version, profile, sessions, history }
  let version: Int
  let profile: PlayerProfile
  let sessions: [DrillSession]
  let history: [PositionRatingSnapshot]?

  init(profile: PlayerProfile, sessions: [DrillSession], history: [PositionRatingSnapshot]) {
    version = 2
    self.profile = profile
    self.sessions = sessions
    self.history = history
  }

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    version = try values.decode(Int.self, forKey: .version)
    guard version == 1 || version == 2 else { throw AeroDataError.unsupportedVersion }
    profile = try values.decode(PlayerProfile.self, forKey: .profile)
    sessions = try values.decode([DrillSession].self, forKey: .sessions)
    history = version == 2 ? try values.decode([PositionRatingSnapshot].self, forKey: .history) : nil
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
