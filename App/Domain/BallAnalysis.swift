import Foundation

enum BallAnalysis {
  private struct Sample {
    let time: Double
    let ball: FieldPoint?
    let radius: Double
    let hip: FieldPoint?
    let leftAnkle: FieldPoint?
    let rightAnkle: FieldPoint?
    let leftKnee: FieldPoint?
    let rightKnee: FieldPoint?
  }

  private struct Rect {
    let left: Double
    let right: Double
    let top: Double
    let bottom: Double

    init(_ first: FieldPoint, _ second: FieldPoint) {
      left = min(first.x, second.x)
      right = max(first.x, second.x)
      top = min(first.y, second.y)
      bottom = max(first.y, second.y)
    }

    var center: FieldPoint { FieldPoint((left + right) / 2, (top + bottom) / 2) }
    var width: Double { right - left }
    var height: Double { bottom - top }

    func contains(_ point: FieldPoint, padding: Double = 0) -> Bool {
      point.x >= left - padding && point.x <= right + padding
        && point.y >= top - padding && point.y <= bottom + padding
    }
  }

  private struct Contact {
    let index: Int
    let left: Bool
  }

  private struct Rebound {
    let index: Int
    let hit: Bool
  }

  static func measure(_ frames: [VisionFrame], setup: VisionSetup) -> VisionEstimate {
    let track = samples(frames)
    guard track.contains(where: { $0.ball != nil }) else {
      return VisionEstimate(warning: "Ball not visible; no score measured.")
    }

    switch setup.drill {
    case .juggling:
      return juggling(track)
    case .wallPassing, .weakFootWallPassing:
      return wallPassing(track, setup: setup)
    case .targetShooting:
      return shooting(track, setup: setup)
    case .firstTouch:
      return firstTouch(track, setup: setup)
    case .longPass:
      return longPass(track, setup: setup)
    default:
      return VisionEstimate(warning: "This drill is not measured by ball analysis.")
    }
  }

  private static func samples(_ frames: [VisionFrame]) -> [Sample] {
    var result: [Sample] = []
    result.reserveCapacity(frames.count)
    var previousTime = -Double.infinity

    for frame in frames {
      guard frame.time.isFinite, frame.time >= 0, frame.time > previousTime else { continue }
      previousTime = frame.time
      result.append(Sample(
        time: frame.time,
        ball: frame.multiplePlayers ? nil : valid(frame.ball),
        radius: frame.ballRadius.flatMap { $0.isFinite && $0 > 0 && $0 < 0.2 ? $0 : nil } ?? 0.012,
        hip: valid(frame.hip),
        leftAnkle: valid(frame.leftAnkle),
        rightAnkle: valid(frame.rightAnkle),
        leftKnee: valid(frame.leftKnee),
        rightKnee: valid(frame.rightKnee)
      ))
    }

    return result
  }

  private static func valid(_ point: FieldPoint?) -> FieldPoint? {
    guard let point, point.x.isFinite, point.y.isFinite,
          (0...1).contains(point.x), (0...1).contains(point.y) else { return nil }
    return point
  }


  private static func bodyScale(_ sample: Sample) -> Double {
    guard let hip = sample.hip else { return 0.34 }
    let lengths = [sample.leftAnkle, sample.rightAnkle].compactMap { ankle -> Double? in
      guard let ankle else { return nil }
      let length = hip.distance(to: ankle)
      return length.isFinite && length > 0.08 && length < 0.95 ? length : nil
    }
    return lengths.min() ?? 0.34
  }

  private static func contactTolerance(_ sample: Sample, scale: Double? = nil) -> Double {
    max(max(sample.radius * 2.5, (scale ?? bodyScale(sample)) * 0.12), 0.009)
  }

  private static func contacts(_ track: [Sample]) -> [Contact] {
    guard track.count > 2 else { return [] }
    var result: [Contact] = []
    var lastTime = -Double.infinity

    for index in 1..<(track.count - 1) {
      let sample = track[index]
      guard let ball = sample.ball,
            let nextBall = track[index + 1].ball,
            sample.time - track[index - 1].time <= 0.18,
            track[index + 1].time - sample.time <= 0.18 else { continue }

      let candidates: [(Bool, FieldPoint)] = [
        sample.leftAnkle.map { (true, $0) }, sample.rightAnkle.map { (false, $0) }
      ].compactMap { $0 }
      guard let nearest = candidates.min(by: { ball.distance(to: $0.1) < ball.distance(to: $1.1) }) else { continue }
      let distance = ball.distance(to: nearest.1)
      let nextAnkle = nearest.0 ? track[index + 1].leftAnkle : track[index + 1].rightAnkle
      let nextDistance = nextAnkle.map { nextBall.distance(to: $0) } ?? nextBall.distance(to: nearest.1)
      let movement = ball.distance(to: nextBall)
      let tolerance = contactTolerance(sample)
      guard distance <= tolerance,
            nextDistance >= distance + max(0.003, bodyScale(sample) * 0.012),
            movement >= max(0.004, bodyScale(sample) * 0.015),
            sample.time - lastTime >= 0.18 else { continue }

      result.append(Contact(index: index, left: nearest.0))
      lastTime = sample.time
    }
    return result
  }

  private static func contiguous(_ first: Sample, _ second: Sample) -> Bool {
    first.ball != nil && second.ball != nil && second.time - first.time <= 0.18
  }

  private static func juggling(_ track: [Sample]) -> VisionEstimate {
    guard track.count > 2 else { return VisionEstimate(warning: "Keep both ankles and ball visible; no complete touches detected.") }
    var run = 0
    var best = 0
    var events: [Double] = []

    for index in 1..<(track.count - 1) {
      let before = track[index - 1]
      let sample = track[index]
      let after = track[index + 1]
      guard contiguous(before, sample), contiguous(sample, after),
            let a = before.ball, let ball = sample.ball, let b = after.ball else {
        run = 0
        continue
      }

      let prominence = max(sample.radius * 0.25, 0.003)
      let bottomBounce = ball.y > a.y + prominence && ball.y > b.y + prominence
      guard bottomBounce else { continue }

      let scale = bodyScale(sample)
      let ankles: [(Bool, FieldPoint)] = [
        sample.leftAnkle.map { (true, $0) }, sample.rightAnkle.map { (false, $0) }
      ].compactMap { $0 }
      let foot = ankles.min { ball.distance(to: $0.1) < ball.distance(to: $1.1) }
      let tolerance = contactTolerance(sample, scale: scale)
      let kneeDistances = [sample.leftKnee, sample.rightKnee].compactMap { $0 }.map { ball.distance(to: $0) }
      let kneeContact = kneeDistances.contains { $0 + scale * 0.025 < (foot.map { ball.distance(to: $0.1) } ?? .infinity) }
      let footMoved = foot.map { selected -> Bool in
        let oldFoot = selected.0 ? before.leftAnkle : before.rightAnkle
        let newFoot = selected.0 ? after.leftAnkle : after.rightAnkle
        guard let oldFoot, let newFoot else { return false }
        return a.distance(to: oldFoot) - ball.distance(to: selected.1) >= scale * 0.012
          || ball.distance(to: selected.1) - b.distance(to: newFoot) >= scale * 0.012
      } ?? false
      let aboveGround = foot.map { ball.y < $0.1.y - max(sample.radius * 0.35, 0.003) } ?? false
      let isFootTouch = foot.map { ball.distance(to: $0.1) <= tolerance } == true
        && !kneeContact && footMoved && aboveGround

      if isFootTouch {
        guard events.last.map({ sample.time - $0 >= 0.16 }) ?? true else { continue }
        run += 1
        best = max(best, run)
        events.append(sample.time)
      } else {
        run = 0
      }
    }

    let warning = best == 0
      ? "Keep both ankles and ball visible; ground bounces and non-foot touches do not score."
      : "Keep both ankles and ball visible; hidden contacts and ground bounces are not scored."
    return VisionEstimate(count: best > 0 ? best : nil, events: events, warning: warning)
  }

  private static func wallPassing(_ track: [Sample], setup: VisionSetup) -> VisionEstimate {
    let rect = Rect(setup.first, setup.second)
    guard valid(setup.first) != nil, valid(setup.second) != nil,
          max(rect.width, rect.height) > 0.025 else {
      return VisionEstimate(warning: "Mark wall target with two distinct visible corners; no score measured.")
    }

    let normalIsX = rect.width < rect.height
    let plane = normalIsX ? rect.center.x : rect.center.y
    let normalSize = normalIsX ? rect.width : rect.height
    let low = normalIsX ? rect.top : rect.left
    let high = normalIsX ? rect.bottom : rect.right
    var rebounds: [Rebound] = []
    var lastEvent = -Double.infinity
    var lastReboundIndex = -1
    let footContacts = contacts(track)

    if track.count > 2 {
      for index in 1..<(track.count - 1) {
        let before = track[index - 1]
        let sample = track[index]
        let after = track[index + 1]
        guard contiguous(before, sample), contiguous(sample, after),
              let a = before.ball, let ball = sample.ball, let b = after.ball else { continue }
        let beforeAxis = normalIsX ? a.x : a.y
        let axis = normalIsX ? ball.x : ball.y
        let afterAxis = normalIsX ? b.x : b.y
        let incoming = axis - beforeAxis
        let outgoing = afterAxis - axis
        let radius = sample.radius
        let tolerance = max(max(0.012, normalSize * 0.75), radius * 2)
        guard incoming * outgoing < 0,
              abs(axis - plane) <= tolerance,
              sample.time - lastEvent >= 0.35 else { continue }
        let tangent = normalIsX ? ball.y : ball.x
        let onMark = tangent >= low - radius && tangent <= high + radius
        let lastContact = footContacts.last { $0.index > lastReboundIndex && $0.index < index }
        let footMatches = setup.leftFoot.map { required in
          lastContact.map { $0.left == required } ?? true
        } ?? true
        rebounds.append(Rebound(index: index, hit: onMark && footMatches))
        lastEvent = sample.time
        lastReboundIndex = index
      }
    }

    let selected = Array(rebounds.prefix(20))
    let count = selected.count == 20 ? selected.filter(\.hit).count : nil
    let warning: String
    if selected.count < 20 {
      warning = "Saw \(selected.count) of 20 rebounds. Check the replay and enter your hits."
    } else if setup.leftFoot == nil {
      warning = "Target rebounds measured; required kicking foot was not selected."
    } else {
      warning = "Check the target and kicking foot on replay."
    }
    return VisionEstimate(count: count, events: selected.map { track[$0.index].time }, warning: warning)
  }

  private static func shooting(_ track: [Sample], setup: VisionSetup) -> VisionEstimate {
    let rect = Rect(setup.first, setup.second)
    guard valid(setup.first) != nil, valid(setup.second) != nil,
          rect.width > 0.008, rect.height > 0.008 else {
      return VisionEstimate(warning: "Mark target with two distinct visible corners; no score measured.")
    }

    var attempts: [(time: Double, hit: Bool)] = []
    let kicks = contacts(track)
    for (position, kick) in kicks.enumerated() {
      guard let start = track[kick.index].ball, let direction = unit(from: start, to: rect.center) else { continue }
      let endIndex = position + 1 < kicks.count ? kicks[position + 1].index : track.count
      guard kick.index + 1 < endIndex else { continue }

      for index in (kick.index + 1)..<endIndex {
        let first = track[index - 1]
        let second = track[index]
        guard contiguous(first, second), let a = first.ball, let b = second.ball else { continue }
        guard let crossing = crossPlane(a, b, first.time, second.time, center: rect.center, normal: direction) else { continue }
        attempts.append((crossing.time, rect.contains(crossing.point, padding: max(first.radius, second.radius))))
        break
      }
    }

    let selected = Array(attempts.prefix(10))
    let count = selected.count == 10 ? selected.filter(\.hit).count : nil
    let warning = selected.count < 10
      ? "Saw \(selected.count) of 10 shots. Check the replay and enter your hits."
      : "Check that each hit went into the marked part of the goal."
    return VisionEstimate(count: count, events: selected.map(\.time), warning: warning)
  }

  private static func firstTouch(_ track: [Sample], setup: VisionSetup) -> VisionEstimate {
    guard valid(setup.first) != nil, valid(setup.second) != nil else {
      return VisionEstimate(warning: "Mark both left and right targets; no score measured.")
    }
    let separation = setup.first.distance(to: setup.second)
    guard separation > 0.04 else { return VisionEstimate(warning: "Left and right target marks are too close; no score measured.") }

    let targets = [setup.first, setup.second]
    let radius = min(max(separation * 0.12, 0.012), 0.08)
    var totals = [0, 0]
    var successes = [0, 0]
    var successTimes: [Double] = []
    let kicks = contacts(track)

    for (position, kick) in kicks.enumerated() {
      guard let start = track[kick.index].ball,
            let next = (kick.index + 1..<min(kick.index + 5, track.count)).first(where: { contiguous(track[kick.index], track[$0]) }),
            let nextBall = track[next].ball else { continue }
      let vx = nextBall.x - start.x
      let vy = nextBall.y - start.y
      let magnitude = hypot(vx, vy)
      guard magnitude >= max(0.006, bodyScale(track[kick.index]) * 0.02) else { continue }
      let velocity = FieldPoint(vx / magnitude, vy / magnitude)
      let scores = targets.map { target -> Double in
        guard let toward = unit(from: start, to: target) else { return -1 }
        return velocity.x * toward.x + velocity.y * toward.y
      }
      guard abs(scores[0] - scores[1]) >= 0.12 else { continue }
      let side = scores[0] > scores[1] ? 0 : 1
      guard scores[side] > 0.2, totals[side] < 10 else { continue }
      let target = targets[side]
      guard let direction = unit(from: start, to: target) else { continue }
      let nextKick = position + 1 < kicks.count ? kicks[position + 1].index : track.count
      var landing: (FieldPoint, Double)?

      if kick.index + 1 < nextKick {
        for index in (kick.index + 1)..<nextKick {
          let first = track[index - 1]
          let second = track[index]
          guard contiguous(first, second), let a = first.ball, let b = second.ball else { continue }
          if let crossing = crossPlane(a, b, first.time, second.time, center: target, normal: direction) {
            landing = (crossing.point, crossing.time)
            break
          }
        }
      }
      guard let landing else { continue }
      totals[side] += 1
      if landing.0.distance(to: target) <= radius {
        successes[side] += 1
        successTimes.append(landing.1)
      }
    }

    let complete = totals[0] >= 10 && totals[1] >= 10
    let warning = complete
      ? "Check which touches reached each corner."
      : "Saw \(totals[0])/10 left and \(totals[1])/10 right. Check both sides on replay."
    return VisionEstimate(
      count: complete ? successes[0] : nil,
      rightCount: complete ? successes[1] : nil,
      events: successTimes,
      warning: warning
    )
  }

  private static func longPass(_ track: [Sample], setup: VisionSetup) -> VisionEstimate {
    guard valid(setup.first) != nil, valid(setup.second) != nil else {
      return VisionEstimate(warning: "Mark target centre and outer rim; no score measured.")
    }
    let outerRadius = setup.first.distance(to: setup.second)
    guard outerRadius > 0.025 else { return VisionEstimate(warning: "Target rim is too close to centre; no score measured.") }

    // The phone faces the rings, not the passer. Use the first bounce of each incoming flight.
    var points: [Int] = []
    var events: [Double] = []
    var descent = 0.0
    for index in track.indices.dropFirst().dropLast() {
      let first = track[index - 1], middle = track[index], last = track[index + 1]
      guard contiguous(first, middle), contiguous(middle, last),
            let a = first.ball, let b = middle.ball, let c = last.ball else {
        descent = 0
        continue
      }
      if b.y > a.y { descent += b.y - a.y } else { descent = 0 }
      guard descent > max(0.04, middle.radius * 3),
            c.y < b.y - max(0.003, middle.radius * 0.25),
            middle.time - (events.last ?? -.infinity) > 2 else { continue }
      let distance = b.distance(to: setup.first)
      points.append(distance <= outerRadius / 3 ? 8 : distance <= outerRadius * 2 / 3 ? 4 : distance <= outerRadius ? 2 : 0)
      events.append(middle.time)
      if points.count == 10 { break }
    }
    let complete = points.count == 10
    return VisionEstimate(points: complete ? points : [], events: events,
                          warning: complete ? "Check each first bounce against the rings." :
                            "Saw \(points.count) of 10 landings. Mark each pass on replay.")
  }

  private static func unit(from first: FieldPoint, to second: FieldPoint) -> FieldPoint? {
    let dx = second.x - first.x
    let dy = second.y - first.y
    let length = hypot(dx, dy)
    guard length.isFinite, length > 0.001 else { return nil }
    return FieldPoint(dx / length, dy / length)
  }

  private static func crossPlane(
    _ first: FieldPoint,
    _ second: FieldPoint,
    _ firstTime: Double,
    _ secondTime: Double,
    center: FieldPoint,
    normal: FieldPoint
  ) -> (point: FieldPoint, time: Double)? {
    let before = (first.x - center.x) * normal.x + (first.y - center.y) * normal.y
    let after = (second.x - center.x) * normal.x + (second.y - center.y) * normal.y
    guard before < 0, after >= 0 else { return nil }
    let fraction = before / (before - after)
    let point = FieldPoint(first.x + (second.x - first.x) * fraction, first.y + (second.y - first.y) * fraction)
    let time = firstTime + (secondTime - firstTime) * fraction
    return (point, time)
  }
}
