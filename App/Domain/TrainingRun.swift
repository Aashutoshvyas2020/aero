import Foundation

/// Attempt IDs link the plan to saved results, so a save followed by an interruption never repeats a drill.
struct TrainingRun: Identifiable, Codable, Equatable {
  static let storageKey = "activeTrainingRun"

  struct Step: Identifiable, Codable, Equatable {
    let id: UUID
    let drill: DrillID
    var times: [Double]
    var recovery: RecoveryClock?
    var videoSeries: VisionSeries?

    init(id: UUID, drill: DrillID, times: [Double] = [], recovery: RecoveryClock? = nil,
         videoSeries: VisionSeries? = nil) {
      self.id = id
      self.drill = drill
      self.times = times
      self.recovery = recovery
      self.videoSeries = videoSeries
    }

    private enum CodingKeys: String, CodingKey {
      case id, drill, times, recovery, videoSeries
    }

    init(from decoder: Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      id = try values.decode(UUID.self, forKey: .id)
      drill = try values.decode(DrillID.self, forKey: .drill)
      times = try values.decodeIfPresent([Double].self, forKey: .times) ?? []
      recovery = try values.decodeIfPresent(RecoveryClock.self, forKey: .recovery)
      videoSeries = try values.decodeIfPresent(VisionSeries.self, forKey: .videoSeries)
    }

    var trials: Int {
      switch drill {
      case .sprint10, .sprint20: 3
      case .coneSlalom, .weakFootSlalom: 2
      case .mile: 1
      default: 0
      }
    }

  }

  let id: UUID
  let target: PositionRole?
  var steps: [Step]
  var rest: RecoveryClock?
  let combineID: UUID?
  let timingMethod: TimingMethod?

  var isCombine: Bool { combineID != nil }

  init(plan: [RecommendedDrill]) {
    id = UUID()
    target = plan.first?.role
    steps = plan.map { Step(id: UUID(), drill: $0.id) }
    rest = nil
    combineID = nil
    timingMethod = nil
  }

  init(combineID: UUID, timingMethod: TimingMethod) {
    id = combineID
    target = nil
    steps = DrillID.allCases.map { Step(id: UUID(), drill: $0) }
    rest = nil
    self.combineID = combineID
    self.timingMethod = timingMethod
  }

  func completed(in sessions: [DrillSession]) -> [DrillSession] {
    steps.compactMap { step in
      sessions.first { $0.id == step.id && $0.drillID == step.drill && $0.combineID == combineID }
    }
  }

  func next(after completed: [DrillSession]) -> Int? {
    steps.firstIndex { step in !completed.contains { $0.id == step.id } }
  }

  func plan(for rating: AeroRating) -> [RecommendedDrill] {
    let all = TrainingRecommendationEngine.plan(for: rating, target: target, limit: DrillID.allCases.count)
    return steps.compactMap { step in all.first { $0.id == step.drill } }
  }

}

struct RecoveryClock: Equatable, Codable {
  let duration: TimeInterval
  private var startedAt: Date?
  private var remainingAtStart: TimeInterval

  init(duration: TimeInterval, at date: Date) {
    self.duration = duration
    remainingAtStart = duration
    startedAt = date
  }

  var isPaused: Bool { startedAt == nil }

  func remaining(at date: Date) -> TimeInterval {
    guard let startedAt else { return remainingAtStart }
    return max(0, remainingAtStart - max(0, date.timeIntervalSince(startedAt)))
  }

  mutating func togglePause(at date: Date) {
    remainingAtStart = remaining(at: date)
    startedAt = isPaused ? date : nil
  }
}
