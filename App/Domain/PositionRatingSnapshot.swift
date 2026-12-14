import Foundation

struct PositionRatingSnapshot: Identifiable, Codable, Equatable, Sendable {
  let id: UUID
  let date: Date
  let version: String
  let referenceOnly: Bool
  let timingMethod: TimingMethod?
  let coverage: Int
  let positions: [PositionRole: Int]
  let attributes: [Attribute: Int]

  init(session: DrillSession, rating: AeroRating) {
    id = session.id
    date = session.performedAt
    version = rating.snapshot.version.model
    referenceOnly = rating.referenceOnly
    timingMethod = rating.timingMethod
    coverage = rating.records.count
    positions = Dictionary(uniqueKeysWithValues: rating.rankings.map { ($0.role, $0.score.displayed) })
    attributes = rating.scores
  }

  func isValid(for session: DrillSession) -> Bool {
    id == session.id && date == session.performedAt && !version.isEmpty && version.count <= 64
      && (0...DrillID.allCases.count).contains(coverage)
      && attributes.count <= coverage && attributes.values.allSatisfy { (0...99).contains($0) }
      && positions.values.allSatisfy { (0...99).contains($0) }
      && (coverage == DrillID.allCases.count
          ? positions.count == PositionRole.allCases.count && attributes.count == Attribute.allCases.count
          : positions.isEmpty)
  }
}
