import Foundation

enum MotionAnalysis {
  private struct Sample {
    let time: Double
    let hip: FieldPoint
    let leftAnkle: FieldPoint?
    let rightAnkle: FieldPoint?
    let ball: FieldPoint?
    let ballRadius: Double?
  }

  private struct Course {
    let origin: FieldPoint
    let dx: Double
    let dy: Double
    let lengthSquared: Double
    let length: Double
    let aspectRatio: Double

    func progress(_ point: FieldPoint) -> Double {
      (((point.x - origin.x) * aspectRatio) * dx + (point.y - origin.y) * dy) / lengthSquared
    }

    func lateral(_ point: FieldPoint) -> Double {
      (((point.x - origin.x) * aspectRatio) * -dy + (point.y - origin.y) * dx) / length
    }

    func point(at progress: Double) -> FieldPoint {
      FieldPoint(origin.x + dx * progress / aspectRatio, origin.y + dy * progress)
    }
  }

  static func measure(_ frames: [VisionFrame], setup: VisionSetup) -> VisionEstimate {
    switch setup.drill {
    case .sprint10, .sprint20:
      measureSprint(frames, setup: setup)
    case .coneSlalom, .weakFootSlalom:
      measureSlalom(frames, setup: setup)
    case .mile:
      measureMile(frames, setup: setup)
    default:
      VisionEstimate()
    }
  }

  private static func measureSprint(_ frames: [VisionFrame], setup: VisionSetup) -> VisionEstimate {
    var warnings: [String] = []
    let samples = collectSamples(frames, warnings: &warnings)
    guard let course = makeCourse(setup.first, setup.second, aspectRatio: setup.aspectRatio, horizontal: true) else {
      warnings.append("Start and finish markers overlap or are invalid; reset calibration and review the clip.")
      return VisionEstimate(warning: warningText(warnings))
    }
    guard samples.count >= 4 else {
      warnings.append("Too few single-player hip samples; record again with the runner visible from start to finish.")
      return VisionEstimate(warning: warningText(warnings))
    }
    guard abs(course.progress(samples[0].hip)) <= 0.05 else {
      warnings.append("Runner did not start near the calibrated marker; review the first frames.")
      return VisionEstimate(warning: warningText(warnings))
    }

    addGapWarning(samples, limit: 0.15, message: "Hip tracking has a gap over 0.15 s; review sprint timing.", to: &warnings)
    let start = sustainedDeparture(
      samples,
      value: { course.progress($0.hip) },
      stillTolerance: 0.012,
      departureThreshold: 0.025,
      confirmDelta: 0.012,
      minimumStill: 0.12,
      sustain: 0.12
    )
    guard let start else {
      warnings.append("No still start followed by sustained forward movement was detected; review the first frames.")
      return VisionEstimate(warning: warningText(warnings))
    }

    var finish: Double?
    for index in 1..<samples.count where samples[index].time >= start {
      let previous = course.progress(samples[index - 1].hip)
      let current = course.progress(samples[index].hip)
      if previous < 1, current >= 1 {
        finish = crossingTime(
          from: previous, at: samples[index - 1].time,
          to: current, at: samples[index].time,
          threshold: 1
        )
        break
      }
    }
    if finish == nil {
      warnings.append("No hip crossing at calibrated finish was detected; review the final frames and finish marker.")
    }
    return VisionEstimate(start: start, finish: finish, warning: warningText(warnings))
  }

  private static func measureSlalom(_ frames: [VisionFrame], setup: VisionSetup) -> VisionEstimate {
    var warnings: [String] = []
    let samples = collectSamples(frames, warnings: &warnings)
    guard let course = makeCourse(setup.first, setup.second, aspectRatio: setup.aspectRatio) else {
      warnings.append("Start and finish markers overlap or are invalid; reset calibration and review the clip.")
      return VisionEstimate(warning: warningText(warnings))
    }
    guard samples.count >= 4 else {
      warnings.append("Too few single-player hip samples; record again with the full slalom visible.")
      return VisionEstimate(warning: warningText(warnings))
    }
    guard abs(course.progress(samples[0].hip)) <= 0.05 else {
      warnings.append("Runner did not start near the first cone; review the first frames.")
      return VisionEstimate(warning: warningText(warnings))
    }

    addGapWarning(samples, limit: 0.5, message: "Hip tracking has a gap over 0.5 s; review slalom timing and cone turns.", to: &warnings)
    let start = sustainedDeparture(
      samples,
      value: { course.progress($0.hip) },
      stillTolerance: 0.012,
      departureThreshold: 0.025,
      confirmDelta: 0.012,
      minimumStill: 0.12,
      sustain: 0.12
    )
    if start == nil {
      warnings.append("No still start followed by sustained movement was detected; review the first frames.")
    }

    var finish: Double?
    if let start {
      for index in 1..<samples.count where samples[index].time >= start {
        let previous = course.progress(samples[index - 1].hip)
        let current = course.progress(samples[index].hip)
        if previous < 1, current >= 1 {
          finish = crossingTime(
            from: previous, at: samples[index - 1].time,
            to: current, at: samples[index].time,
            threshold: 1
          )
          break
        }
      }
    }
    if finish == nil {
      warnings.append("No hip crossing at calibrated finish was detected; review the final frames and finish marker.")
    }

    let startLateral = course.lateral(samples[0].hip)
    let gates = (0..<6).map { Double($0) / 5 }
    var strongestOffset = Array(repeating: 0.0, count: gates.count)
    var sideAtGate = Array(repeating: 0, count: gates.count)
    var gateHasBall = Array(repeating: false, count: gates.count)
    var touchEvents: [Double] = []
    var touched = Set<Int>()

    for sample in samples {
      let progress = course.progress(sample.hip)
      guard progress >= 0, progress <= 1,
            start.map({ sample.time >= $0 }) ?? false,
            finish.map({ sample.time <= $0 }) ?? true
      else { continue }

      let offset = course.lateral(sample.hip) - startLateral
      for gateIndex in gates.indices where abs(progress - gates[gateIndex]) <= 0.045 {
        if abs(offset) > strongestOffset[gateIndex] {
          strongestOffset[gateIndex] = abs(offset)
          sideAtGate[gateIndex] = offset < 0 ? -1 : 1
        }

        guard let ball = sample.ball,
              let radius = sample.ballRadius,
              radius.isFinite, radius > 0
        else { continue }
        gateHasBall[gateIndex] = true
        let cone = course.point(at: gates[gateIndex])
        if setup.imageDistance(ball, cone) <= max(radius * 1.5, course.length * 0.01), touched.insert(gateIndex).inserted {
          touchEvents.append(sample.time)
        }
      }
    }

    let weaveThreshold = max(course.length * 0.015, 0.003)
    let observedGates = strongestOffset.indices.filter { strongestOffset[$0] >= weaveThreshold }
    let alternates = observedGates.count == 6 && (1..<6).allSatisfy { sideAtGate[$0] != sideAtGate[$0 - 1] }
    if !alternates {
      warnings.append("The hip path did not clearly weave around all six cones; review each turn manually.")
    }

    let count: Int?
    if gateHasBall.allSatisfy({ $0 }) {
      count = touched.count
      warnings.append("Cone-touch count is an estimate from ball proximity; inspect the six cone passes before applying penalties.")
    } else {
      count = nil
      warnings.append("Ball evidence is missing near one or more cones; count cone touches manually.")
    }

    if setup.drill == .weakFootSlalom {
      addWeakFootWarning(samples, setup: setup, warnings: &warnings)
    }

    return VisionEstimate(
      start: start,
      finish: finish,
      count: count,
      events: touchEvents,
      warning: warningText(warnings)
    )
  }

  private static func measureMile(_ frames: [VisionFrame], setup: VisionSetup) -> VisionEstimate {
    var warnings: [String] = []
    let samples = collectSamples(frames, warnings: &warnings)
    guard setup.laps >= 1, setup.laps <= 4 else {
      warnings.append("Select one to four return passes through the start line, then review the lap count.")
      return VisionEstimate(warning: warningText(warnings))
    }
    guard setup.first.x.isFinite, (0...1).contains(setup.first.x) else {
      warnings.append("Start-line position is invalid; reset the line and review the clip.")
      return VisionEstimate(warning: warningText(warnings))
    }
    guard samples.count >= 4 else {
      warnings.append("Too few single-player hip samples; record again with the start line and runner visible.")
      return VisionEstimate(warning: warningText(warnings))
    }

    let line = setup.first.x
    if abs(samples[0].hip.x - line) > 0.04 {
      warnings.append("Runner did not begin near the calibrated start line; review line placement and the first frames.")
      return VisionEstimate(warning: warningText(warnings))
    }

    let start = sustainedDeparture(
      samples,
      value: { abs($0.hip.x - line) },
      stillTolerance: 0.01,
      departureThreshold: 0.025,
      confirmDelta: 0.012,
      minimumStill: 0.25,
      sustain: 0.25
    )
    guard let start else {
      warnings.append("No still departure from the start line was detected; review the first frames.")
      return VisionEstimate(warning: warningText(warnings))
    }

    let deadband = 0.02
    var direction = 0
    var lastAway: Sample?
    var crossings: [Double] = []
    for sample in samples where sample.time > start {
      let offset = sample.hip.x - line
      let side = offset >= deadband ? 1 : (offset <= -deadband ? -1 : 0)
      guard side != 0 else { continue }
      if direction == 0 { direction = side }
      if side != direction {
        lastAway = sample
        continue
      }
      // Leaving the frame and reappearing on the other side isn't a lap.
      if let lastAway, sample.time - lastAway.time <= 1,
         let crossing = crossingTime(
           from: lastAway.hip.x, at: lastAway.time,
           to: sample.hip.x, at: sample.time,
           threshold: line
         ) {
        crossings.append(crossing)
        if crossings.count == setup.laps { break }
      }
      lastAway = nil
    }

    let finish = crossings.count == setup.laps ? crossings.last : nil
    if finish == nil {
      warnings.append("Only \(crossings.count) of \(setup.laps) return passes crossed the start line; review the remaining lap frames.")
    }
    return VisionEstimate(start: start, finish: finish, events: crossings, warning: warningText(warnings))
  }

  private static func collectSamples(_ frames: [VisionFrame], warnings: inout [String]) -> [Sample] {
    var samples: [Sample] = []
    var previousTime: Double?
    var invalidTime = false
    var missingHip = false
    var multiplePlayers = false
    for frame in frames {
      guard frame.time.isFinite, frame.time >= 0,
            previousTime.map({ frame.time > $0 }) ?? true
      else {
        invalidTime = true
        continue
      }
      previousTime = frame.time
      if frame.multiplePlayers {
        multiplePlayers = true
        continue
      }
      guard let hip = frame.hip, hip.x.isFinite, hip.y.isFinite else {
        missingHip = true
        continue
      }
      let leftAnkle = frame.leftAnkle.flatMap { $0.x.isFinite && $0.y.isFinite ? $0 : nil }
      let rightAnkle = frame.rightAnkle.flatMap { $0.x.isFinite && $0.y.isFinite ? $0 : nil }
      let ball = frame.ball.flatMap { $0.x.isFinite && $0.y.isFinite ? $0 : nil }
      let radius = frame.ballRadius.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
      samples.append(Sample(time: frame.time, hip: hip, leftAnkle: leftAnkle, rightAnkle: rightAnkle, ball: ball, ballRadius: radius))
    }
    if invalidTime { warnings.append("Some frame timestamps were invalid or out of order; review event timing.") }
    if multiplePlayers { warnings.append("Multiple players were visible; review track identity before saving.") }
    if missingHip { warnings.append("Hip tracking dropped in part of the clip; review start and finish timing.") }
    return samples
  }

  private static func makeCourse(
    _ first: FieldPoint,
    _ second: FieldPoint,
    aspectRatio: Double,
    horizontal: Bool = false
  ) -> Course? {
    guard first.x.isFinite, first.y.isFinite, second.x.isFinite, second.y.isFinite else { return nil }
    let dx = (second.x - first.x) * aspectRatio
    let dy = horizontal ? 0 : second.y - first.y
    let lengthSquared = dx * dx + dy * dy
    guard lengthSquared.isFinite, lengthSquared > 0.0004 else { return nil }
    return Course(
      origin: first, dx: dx, dy: dy, lengthSquared: lengthSquared,
      length: sqrt(lengthSquared), aspectRatio: aspectRatio
    )
  }

  private static func sustainedDeparture(
    _ samples: [Sample],
    value: (Sample) -> Double,
    stillTolerance: Double,
    departureThreshold: Double,
    confirmDelta: Double,
    minimumStill: Double,
    sustain: Double
  ) -> Double? {
    guard samples.count >= 4 else { return nil }
    let initial = value(samples[0])
    var stillEnd = 1
    while stillEnd < samples.count, abs(value(samples[stillEnd]) - initial) <= stillTolerance {
      stillEnd += 1
    }
    guard stillEnd < samples.count,
          stillEnd >= 3,
          samples[stillEnd - 1].time - samples[0].time >= minimumStill
    else { return nil }

    var sum = 0.0
    for index in 0..<stillEnd { sum += value(samples[index]) }
    let baseline = sum / Double(stillEnd)
    let departureLevel = baseline + departureThreshold
    let onsetLevel = baseline + departureThreshold * 0.35

    for index in stillEnd..<samples.count {
      guard value(samples[index]) >= departureLevel,
            index == stillEnd || value(samples[index - 1]) < departureLevel
      else { continue }
      var confirmIndex = index + 1
      while confirmIndex < samples.count,
            samples[confirmIndex].time - samples[index].time < sustain {
        confirmIndex += 1
      }
      guard confirmIndex < samples.count,
            value(samples[confirmIndex]) >= value(samples[index]) + confirmDelta
      else { continue }

      var before = index - 1
      while before >= 0, value(samples[before]) > onsetLevel { before -= 1 }
      if before >= 0,
         let time = crossingTime(
           from: value(samples[before]), at: samples[before].time,
           to: value(samples[index]), at: samples[index].time,
           threshold: onsetLevel
         ) {
        return time
      }
      return samples[index].time
    }
    return nil
  }

  private static func crossingTime(
    from startValue: Double,
    at startTime: Double,
    to endValue: Double,
    at endTime: Double,
    threshold: Double
  ) -> Double? {
    let delta = endValue - startValue
    guard delta.isFinite, delta != 0, endTime >= startTime else { return nil }
    let fraction = (threshold - startValue) / delta
    guard fraction >= 0, fraction <= 1 else { return nil }
    return startTime + (endTime - startTime) * fraction
  }

  private static func addWeakFootWarning(_ samples: [Sample], setup: VisionSetup, warnings: inout [String]) {
    guard let weakFootIsLeft = setup.leftFoot else {
      warnings.append("Weak foot is not selected; review foot use manually.")
      return
    }
    var trackedContacts = 0
    var otherFootContacts = 0
    var missingWeakFoot = 0
    for sample in samples {
      guard let ball = sample.ball, let radius = sample.ballRadius else { continue }
      let weakAnkle = weakFootIsLeft ? sample.leftAnkle : sample.rightAnkle
      let otherAnkle = weakFootIsLeft ? sample.rightAnkle : sample.leftAnkle
      guard let weakAnkle, let otherAnkle else {
        missingWeakFoot += 1
        continue
      }
      let weakDistance = setup.imageDistance(ball, weakAnkle)
      let otherDistance = setup.imageDistance(ball, otherAnkle)
      guard min(weakDistance, otherDistance) <= radius * 2.5 else { continue }
      trackedContacts += 1
      if otherDistance + radius * 0.25 < weakDistance { otherFootContacts += 1 }
    }
    if trackedContacts == 0 || missingWeakFoot > trackedContacts {
      warnings.append("Weak-foot ankle tracking is incomplete near the ball; review foot use.")
    } else if otherFootContacts >= 3 && otherFootContacts * 2 >= trackedContacts {
      warnings.append("Ball was repeatedly nearer the other foot; review weak-foot-only compliance.")
    }
  }

  private static func addGapWarning(_ samples: [Sample], limit: Double, message: String, to warnings: inout [String]) {
    guard samples.count > 1 else { return }
    for index in 1..<samples.count where samples[index].time - samples[index - 1].time > limit {
      warnings.append(message)
      return
    }
  }

  private static func warningText(_ warnings: [String]) -> String? {
    warnings.first
  }
}
