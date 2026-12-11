import Foundation

enum Attribute: String, CaseIterable, Identifiable, Codable, Sendable {
  case passing, shooting, ballControl, speed, weakFoot, physical

  var id: String { rawValue }

  var title: String {
    switch self {
    case .passing: "Passing"
    case .shooting: "Shooting"
    case .ballControl: "Ball Control"
    case .speed: "Speed"
    case .weakFoot: "Weak Foot"
    case .physical: "Physical"
    }
  }

  var code: String {
    switch self {
    case .passing: "PAS"
    case .shooting: "SHO"
    case .ballControl: "CTL"
    case .speed: "SPD"
    case .weakFoot: "WKF"
    case .physical: "PHY"
    }
  }
}

enum DrillID: String, CaseIterable, Identifiable, Codable, Sendable {
  case sprint10, sprint20, juggling, coneSlalom, firstTouch, longPass
  case mile, wallPassing, targetShooting, weakFootSlalom, weakFootWallPassing

  var id: String { rawValue }

  fileprivate var recordsTimingMethod: Bool { self == .sprint10 || self == .sprint20 }

  fileprivate var usesSeconds: Bool {
    recordsTimingMethod || self == .coneSlalom || self == .weakFootSlalom || self == .mile
  }
}

struct DrillDefinition: Identifiable, Codable, Equatable, Sendable {
  let id: DrillID
  let title: String
  let attribute: Attribute
  let equipment: String
  let instructions: String
  let unit: String
  let protocolVersion: Int
  let lowerIsBetter: Bool

  static let catalog: [DrillDefinition] = {
    guard let url = Bundle.main.url(forResource: "drills", withExtension: "json")
      ?? Bundle.main.url(forResource: "drills", withExtension: "json", subdirectory: "Catalog")
      ?? Bundle.main.url(forResource: "drills", withExtension: "json", subdirectory: "Resources/Catalog")
    else {
      fatalError("Missing bundled drill catalog (drills.json).")
    }
    do {
      return try loadCatalog(from: url)
    } catch {
      fatalError("Invalid bundled drill catalog: \(error)")
    }
  }()

  static func loadCatalog(from url: URL) throws -> [Self] {
    let drills = try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
    guard drills.count == DrillID.allCases.count,
          Set(drills.map(\.id)) == Set(DrillID.allCases),
          drills.allSatisfy({ drill in
            drill.protocolVersion == 1 && drill.lowerIsBetter == drill.id.usesSeconds
              && [drill.title, drill.equipment, drill.instructions, drill.unit].allSatisfy {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              }
          }) else {
      throw CatalogError.invalidDefinitions
    }
    return drills
  }

  func formattedResult(_ result: Double) -> String {
    result.formatted(.number.precision(.fractionLength(id.usesSeconds ? 2 : 0)))
  }

  func personalBest(in sessions: [DrillSession], timingMethod: TimingMethod? = nil) -> DrillSession? {
    let compatible = sessions.lazy.filter { $0.drillID == id && $0.protocolVersion == protocolVersion }
    let method = if id.recordsTimingMethod, timingMethod == nil {
      compatible.max { $0.performedAt < $1.performedAt }?.timingMethod
    } else {
      timingMethod
    }
    return compatible.filter { $0.timingMethod == method }.max { first, second in
      if first.result == second.result { return first.performedAt < second.performedAt }
      return lowerIsBetter ? first.result > second.result : first.result < second.result
    }
  }

  private enum CatalogError: LocalizedError {
    case invalidDefinitions

    var errorDescription: String? { "The drill catalog contains missing, duplicate or invalid definitions." }
  }
}
