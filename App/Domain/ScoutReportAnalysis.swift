import Foundation

struct ScoutReportExtremes: Equatable, Sendable {
  let highestScore: Int
  let highestAttributes: [Attribute]
  let lowestScore: Int
  let lowestAttributes: [Attribute]
}

enum ScoutReportAnalysis {
  static func extremes(in scores: [Attribute: Int]) -> ScoutReportExtremes? {
    let measured = Attribute.allCases.compactMap { attribute in
      scores[attribute].map { (attribute, $0) }
    }
    guard let highest = measured.map(\.1).max(), let lowest = measured.map(\.1).min() else { return nil }
    return ScoutReportExtremes(
      highestScore: highest,
      highestAttributes: measured.filter { $0.1 == highest }.map(\.0),
      lowestScore: lowest,
      lowestAttributes: measured.filter { $0.1 == lowest }.map(\.0)
    )
  }

  static func observations(for rating: AeroRating) -> [String] {
    let scores = rating.scores
    guard let extremes = extremes(in: scores) else {
      return ["No drill results yet."]
    }

    var observations = ["\(scores.count) of \(Attribute.allCases.count) attributes measured across \(rating.records.count) of \(DrillID.allCases.count) drills."]
    if scores.count == 1 {
      observations.append("A single skill isn’t enough to identify a strength or gap.")
    } else if extremes.highestScore == extremes.lowestScore {
      observations.append("All measured attributes are tied at \(extremes.highestScore).")
    } else {
      let lowest = extremes.lowestAttributes.map(\.title).joined(separator: ", ")
      let highest = extremes.highestAttributes.map(\.title).joined(separator: ", ")
      observations.append("Measured range: \(lowest) (\(extremes.lowestScore)) to \(highest) (\(extremes.highestScore)).")
    }
    if let next = TrainingRecommendationEngine.plan(for: rating, target: rating.preferred, limit: 1).first {
      if next.best == nil {
        observations.append("Test \(next.attribute.title) next to fill a gap in the assessment.")
      } else if next.goal != nil {
        let role = rating.preferred.map { " for \($0.title)" } ?? ""
        observations.append("Focus on \(next.attribute.title)\(role). Try to beat your best under the same conditions.")
      }
    }
    if rating.referenceOnly {
      observations.append("Reference-only estimate is outside the 16–17 benchmark cohort.")
    }
    return observations
  }
}
