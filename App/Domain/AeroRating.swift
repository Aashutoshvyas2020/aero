import Foundation

/// Selects recorded results for the observed benchmark without interpreting the source profile’s U15 label.
enum AeroRating {
  static func configuration(for profile: PlayerProfile, asOf date: Date) -> RatingConfiguration? {
    let configuration = RatingConfiguration.observed
    guard let age = profile.age(on: date), configuration.benchmarkAges.contains(age) else { return nil }
    return configuration
  }

  static func snapshot(for profile: PlayerProfile, sessions: [DrillSession], asOf date: Date) -> RatingSnapshot? {
    guard let configuration = configuration(for: profile, asOf: date) else { return nil }

    var personalBests: [DrillID: Double] = [:]
    var timedBests: [TimingMethod: [DrillID: Double]] = [:]
    var timedDrills: Set<DrillID> = []
    let timingMethod = configuration.version.timingMethod

    for session in sessions {
      guard session.performedAt <= date, session.protocolVersion == configuration.protocolVersion,
            let test = configuration.drills[session.drillID],
            let ageAtAttempt = profile.age(on: session.performedAt),
            configuration.benchmarkAges.contains(ageAtAttempt) else { continue }

      if let method = session.timingMethod {
        guard timingMethod == nil || timingMethod == method else { continue }
        timedDrills.insert(session.drillID)
        let previous = timedBests[method]?[session.drillID]
        timedBests[method, default: [:]][session.drillID] = try? RatingEngine.updatePersonalBest(
          previous: previous, candidate: session.result, lowerIsBetter: test.lowerIsBetter
        )
      } else {
        personalBests[session.drillID] = try? RatingEngine.updatePersonalBest(
          previous: personalBests[session.drillID], candidate: session.result, lowerIsBetter: test.lowerIsBetter
        )
      }
    }

    // An unknown reference protocol does not support joining electronic and hand-timed records.
    if timedBests.count == 1, let bests = timedBests.values.first {
      for (drill, best) in bests {
        personalBests[drill] = best
        timedDrills.remove(drill)
      }
    }
    return RatingEngine.calculate(personalBests: personalBests, unavailable: timedDrills,
                                  position: profile.position, using: configuration)
  }
}
