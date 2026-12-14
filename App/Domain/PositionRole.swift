/// Drills measure neither playing side nor defensive actions. Mirror roles share one estimate.
enum PositionRole: String, CaseIterable, Identifiable, Codable, Sendable {
  case striker = "ST", forward = "CF", winger = "LW/RW"
  case attackingMidfield = "CAM", midfield = "CM", defensiveMidfield = "CDM", wideMidfield = "LM/RM"
  case fullback = "LB/RB", wingback = "LWB/RWB", centerBack = "CB"

  var id: String { rawValue }

  var positions: [PlayingPosition] {
    switch self {
    case .striker: [.striker]
    case .forward: [.centerForward]
    case .winger: [.leftWing, .rightWing]
    case .attackingMidfield: [.attackingMidfielder]
    case .midfield: [.centralMidfielder]
    case .defensiveMidfield: [.defensiveMidfielder]
    case .wideMidfield: [.leftMidfielder, .rightMidfielder]
    case .fullback: [.leftBack, .rightBack]
    case .wingback: [.leftWingBack, .rightWingBack]
    case .centerBack: [.centerBack]
    }
  }

  var title: String {
    switch self {
    case .winger: "Winger"
    case .wideMidfield: "Wide Midfielder"
    case .fullback: "Fullback"
    case .wingback: "Wingback"
    default: positions[0].title
    }
  }

  static let midfieldFit = "central-midfielder-fit-v1"
  static let estimates = "outfield-estimates-v1"
  var weightVersion: String { self == .midfield ? Self.midfieldFit : Self.estimates }

  // Only CM reproduces the observed scoring sequence. No role is validated against match outcomes.
  var weights: [Attribute: Double] {
    switch self {
    case .midfield:
      [.passing: 0.255, .shooting: 0.125, .ballControl: 0.255, .speed: 0.085, .weakFoot: 0.135, .physical: 0.145]
    case .striker:
      [.passing: 0.08, .shooting: 0.36, .ballControl: 0.18, .speed: 0.20, .weakFoot: 0.11, .physical: 0.07]
    case .forward:
      [.passing: 0.18, .shooting: 0.27, .ballControl: 0.25, .speed: 0.11, .weakFoot: 0.12, .physical: 0.07]
    case .winger:
      [.passing: 0.13, .shooting: 0.15, .ballControl: 0.26, .speed: 0.27, .weakFoot: 0.11, .physical: 0.08]
    case .attackingMidfield:
      [.passing: 0.28, .shooting: 0.17, .ballControl: 0.27, .speed: 0.09, .weakFoot: 0.12, .physical: 0.07]
    case .defensiveMidfield:
      [.passing: 0.30, .shooting: 0.04, .ballControl: 0.19, .speed: 0.11, .weakFoot: 0.11, .physical: 0.25]
    case .wideMidfield:
      [.passing: 0.24, .shooting: 0.09, .ballControl: 0.19, .speed: 0.19, .weakFoot: 0.11, .physical: 0.18]
    case .fullback:
      [.passing: 0.22, .shooting: 0.03, .ballControl: 0.13, .speed: 0.26, .weakFoot: 0.10, .physical: 0.26]
    case .wingback:
      [.passing: 0.19, .shooting: 0.07, .ballControl: 0.15, .speed: 0.23, .weakFoot: 0.08, .physical: 0.28]
    case .centerBack:
      [.passing: 0.26, .shooting: 0.02, .ballControl: 0.14, .speed: 0.21, .weakFoot: 0.07, .physical: 0.30]
    }
  }
}

extension PlayingPosition {
  var role: PositionRole? { PositionRole.allCases.first { $0.positions.contains(self) } }
}
