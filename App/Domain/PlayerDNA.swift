import Foundation

enum ArchetypeCategory: String, CaseIterable, Identifiable, Sendable {
  case attack, midfield, widePlay

  var id: Self { self }

  var title: String {
    switch self {
    case .attack: "Attack"
    case .midfield: "Midfield"
    case .widePlay: "Wide Play"
    }
  }
}

enum PlayerArchetype: String, CaseIterable, Identifiable, Codable, Sendable {
  case creativeWinger, clinicalFinisher, boxToBoxMidfielder, attackingFullback

  var id: Self { self }

  var title: String {
    switch self {
    case .creativeWinger: "Creative Winger"
    case .clinicalFinisher: "Clinical Finisher"
    case .boxToBoxMidfielder: "Box-to-Box Midfielder"
    case .attackingFullback: "Attacking Fullback"
    }
  }

  var description: String {
    switch self {
    case .creativeWinger: "Carry the ball at pace, create chances, and use both feet."
    case .clinicalFinisher: "Turn chances into goals with sharp shooting and movement."
    case .boxToBoxMidfielder: "Link play with passing, movement, and physical repeat effort."
    case .attackingFullback: "Support wide attacks with pace, passing, and recovery fitness."
    }
  }

  var category: ArchetypeCategory {
    switch self {
    case .creativeWinger, .attackingFullback: .widePlay
    case .clinicalFinisher: .attack
    case .boxToBoxMidfielder: .midfield
    }
  }

  // Skill-mix profiles describe Aero archetypes, not professional players or position ratings.
  var weights: [Attribute: Double] {
    switch self {
    case .creativeWinger:
      [.passing: 0.16, .shooting: 0.12, .ballControl: 0.28, .speed: 0.25, .weakFoot: 0.14, .physical: 0.05]
    case .clinicalFinisher:
      [.passing: 0.08, .shooting: 0.36, .ballControl: 0.17, .speed: 0.20, .weakFoot: 0.12, .physical: 0.07]
    case .boxToBoxMidfielder:
      [.passing: 0.20, .shooting: 0.10, .ballControl: 0.18, .speed: 0.17, .weakFoot: 0.10, .physical: 0.25]
    case .attackingFullback:
      [.passing: 0.20, .shooting: 0.05, .ballControl: 0.15, .speed: 0.24, .weakFoot: 0.11, .physical: 0.25]
    }
  }

  var focusAttributes: [Attribute] {
    Attribute.allCases.sorted {
      let lhs = weights[$0]!
      let rhs = weights[$1]!
      return lhs == rhs ? $0.rawValue < $1.rawValue : lhs > rhs
    }.prefix(3).map { $0 }
  }
}

struct StyleMatch: Identifiable, Equatable, Sendable {
  let style: PlayerArchetype
  let percent: Int

  var id: PlayerArchetype { style }
}

enum PlayerDNA {
  static func matches(for rating: AeroRating) -> [StyleMatch] {
    let attributes = Attribute.allCases
    guard rating.snapshot.isComplete else { return [] }

    let values = attributes.map { rating.snapshot.attributes[$0]!.measured!.raw }
    let total = values.reduce(0, +)
    guard total > 0 else { return [] }
    let shares = values.map { $0 / total }
    var ranked: [(style: PlayerArchetype, overlap: Double)] = []
    for style in PlayerArchetype.allCases {
      let weights = style.weights
      var overlap = 0.0
      for (index, attribute) in attributes.enumerated() {
        overlap += min(shares[index], weights[attribute]!)
      }
      ranked.append((style, overlap))
    }
    ranked.sort {
      $0.overlap == $1.overlap ? $0.style.rawValue < $1.style.rawValue : $0.overlap > $1.overlap
    }
    return ranked.map { StyleMatch(style: $0.style, percent: Int(($0.overlap * 100).rounded())) }
  }
}
