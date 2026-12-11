import SwiftUI
import simd

struct AeroKickoffArtwork: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @State private var presented = false
  @State private var visible = false
  @State private var startedAt: Date?
  @State private var elapsed: TimeInterval = 0

  var body: some View {
    let dark = colorScheme == .dark
    let playing = presented && visible && scenePhase == .active && !reduceMotion
    let frame = RoundedRectangle(cornerRadius: 30)

    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing)) { timeline in
      let time = elapsed + (startedAt.map { max(0, timeline.date.timeIntervalSince($0)) } ?? 0)
      KickoffFrame(time: time, dark: dark)
    }
    .background {
      Canvas(opaque: true) { context, size in
        KickoffProjection(size: size).drawPitch(in: context, dark: dark)
      }
    }
    .frame(idealHeight: 380)
    .clipShape(frame)
    .overlay {
      frame.strokeBorder(.white.opacity(dark ? 0.18 : 0.52), lineWidth: 1)
    }
    .accessibilityHidden(true)
    .allowsHitTesting(false)
    .onScrollVisibilityChange(threshold: 0.45) { visible = $0 }
    .onAppear { presented = true }
    .onDisappear {
      presented = false
      setPlaying(false)
    }
    .onChange(of: playing, initial: true) { _, playing in setPlaying(playing) }
  }

  private func setPlaying(_ playing: Bool) {
    if playing, startedAt == nil {
      startedAt = .now
    } else if !playing, let start = startedAt {
      elapsed += max(0, Date.now.timeIntervalSince(start))
      startedAt = nil
    }
  }
}

private struct KickoffPose {
  static let maximumLift: CGFloat = 0.21
  let angle: Double
  let lift: CGFloat

  init(time: TimeInterval) {
    let entry = min(time / 0.88, 1)
    let remaining = 1 - entry
    let roll = time.truncatingRemainder(dividingBy: 7.6) / 7.6
    let arc = 4 * entry * remaining
    angle = -0.32 + 4.3 * (1 - remaining * remaining * remaining) + 2 * .pi * roll
    lift = Self.maximumLift * CGFloat(arc * arc)
  }
}

private struct KickoffFrame: View {
  private static let spinAxis = simd_normalize(SIMD3<Double>(0.29, 0.87, -0.40))
  let time: TimeInterval
  let dark: Bool

  var body: some View {
    Canvas { context, size in
      let scene = KickoffProjection(size: size)
      let pose = KickoffPose(time: time)
      let lift = pose.lift
      scene.drawTactics(in: context, time: time, dark: dark)
      scene.drawShadow(in: context, lift: lift, dark: dark)

      let spin = KickoffProjection.tilt * simd_double3x3(simd_quatd(angle: pose.angle, axis: Self.spinAxis))
      let warmInk = Color(red: 0.16, green: 0.095, blue: 0.081)
      let keyLight = SIMD3<Double>(-0.53, 0.66, 0.53)
      let fillLight = SIMD3<Double>(0.83, -0.24, 0.49)
      let disk = Path(ellipseIn: CGRect(
        x: scene.center.x - scene.radius, y: scene.center.y - scene.radius,
        width: 2 * scene.radius, height: 2 * scene.radius
      ))
      func color(_ rgb: SIMD3<Double>) -> Color {
        Color(red: min(1, rgb.x), green: min(1, rgb.y), blue: min(1, rgb.z))
      }

      var surface = context
      surface.translateBy(x: scene.radius * lift * 0.38, y: -scene.radius * lift)
      surface.clip(to: disk)
      surface.fill(disk, with: .color(warmInk))
      var seams = Path()
      for panel in KickoffPanel.mesh {
        let normal = spin * panel.normal
        // Even the widest panel can't reach the front cap with its normal this far back.
        guard normal.z > -0.4 else { continue }
        var visible = false
        var outline = Path()
        for index in panel.rim.indices {
          let point = spin * panel.rim[index]
          visible = visible || point.z >= scene.horizon
          let position = scene.surfacePoint(point)
          if index == 0 { outline.move(to: position) } else { outline.addLine(to: position) }
        }
        guard visible else { continue }
        outline.closeSubpath()

        let location = scene.surfacePoint(normal)
        let key = max(0, simd_dot(normal, keyLight))
        let fill = max(0, simd_dot(normal, fillLight))
        let shade = (dark ? 0.46 : 0.64) + key * (dark ? 0.47 : 0.31)
        let tint = panel.tint * shade + SIMD3<Double>(0.19, 0.079, 0.029) * fill
        let span = scene.radius * 0.27
        surface.fill(outline, with: .linearGradient(
          Gradient(colors: [color(tint + SIMD3(repeating: 0.035)), color(tint * 0.91)]),
          startPoint: CGPoint(x: location.x - span, y: location.y - span),
          endPoint: CGPoint(x: location.x + span, y: location.y + span)
        ))
        seams.addPath(outline)
      }
      surface.stroke(seams, with: .color(warmInk.opacity(0.55)), style: StrokeStyle(
        lineWidth: scene.radius * 0.012, lineCap: .round, lineJoin: .round
      ))
      surface.fill(disk, with: .radialGradient(
        Gradient(colors: [Color(red: 1, green: 0.93, blue: 0.79).opacity(dark ? 0.37 : 0.27), .clear]),
        center: CGPoint(x: scene.center.x - scene.radius * 0.41, y: scene.center.y - scene.radius * 0.52),
        startRadius: 0, endRadius: scene.radius * 0.88
      ))
      surface.fill(disk, with: .linearGradient(
        Gradient(colors: [.clear, warmInk.opacity(dark ? 0.37 : 0.24)]),
        startPoint: scene.center, endPoint: CGPoint(x: scene.center.x, y: scene.center.y + scene.radius)
      ))
      surface.stroke(disk, with: .linearGradient(
        Gradient(stops: [
          .init(color: Color(red: 1, green: 0.97, blue: 0.84), location: 0.05),
          .init(color: .clear, location: 0.48),
          .init(color: Color(red: 1, green: 0.55, blue: 0.25).opacity(0.92), location: 1)
        ]),
        startPoint: CGPoint(x: scene.center.x - scene.radius, y: scene.center.y - scene.radius),
        endPoint: CGPoint(x: scene.center.x + scene.radius, y: scene.center.y + scene.radius * 0.48)
      ), lineWidth: scene.radius * 0.047)
    }
  }
}

private struct KickoffProjection {
  private static let camera = 5.6
  private static let perspective = sqrt(camera * camera - 1)
  static let tilt = simd_double3x3(columns: (
    SIMD3(1, 0, 0), SIMD3(0, 0.95, 0.31225), SIMD3(0, -0.31225, 0.95)
  ))
  private static let circle = (0..<40).map { index in
    let angle = Double(index) * .pi / 20
    return SIMD2(0.59 * cos(angle), 0.62 * sin(angle))
  }
  private static let defenders: [(x: Double, z: Double, phase: Double)] = [
    (-0.86, 0.36, 0), (-0.29, 0.53, 2.2), (0.64, 0.90, 4.3)
  ]
  private let size: CGSize
  let center: CGPoint
  let radius: CGFloat
  var horizon: Double { 1 / Self.camera }

  init(size: CGSize) {
    self.size = size
    // The welcome action floats over the touchline; keep the ball and player markers above it.
    let stageHeight = max(size.height * 0.6, size.height - 68)
    center = CGPoint(x: size.width * 0.5, y: stageHeight * 0.465)
    radius = min(size.width * 0.335, stageHeight * 0.36)
    let rim = radius * 1.024
    let lift = radius * KickoffPose.maximumLift
    assert(center.y - rim - lift >= 0 && center.y + rim <= size.height
           && center.x + rim + lift * 0.38 <= size.width, "The ball must fit at full lift.")
  }

  private func project(_ point: SIMD3<Double>) -> CGPoint {
    let scale = radius * CGFloat(Self.perspective / (Self.camera - point.z))
    return CGPoint(x: center.x + CGFloat(point.x) * scale, y: center.y - CGFloat(point.y) * scale)
  }

  func surfacePoint(_ point: SIMD3<Double>) -> CGPoint {
    if point.z >= horizon { return project(point) }
    // Collapse occluded arcs onto the exact perspective limb without drawing back faces.
    let scale = radius / CGFloat(hypot(point.x, point.y))
    return CGPoint(x: center.x + CGFloat(point.x) * scale, y: center.y - CGFloat(point.y) * scale)
  }

  private func ground(_ x: Double, _ z: Double) -> CGPoint {
    let point = project(Self.tilt * SIMD3(x, -1.17, z))
    return CGPoint(x: point.x, y: center.y + radius * 0.45 + (point.y - center.y) * 0.55)
  }

  @MainActor
  func drawPitch(in context: GraphicsContext, dark: Bool) {
    let bounds = Path(CGRect(origin: .zero, size: size))
    let sky = dark ? Color(red: 0.048, green: 0.071, blue: 0.11) : Color(red: 0.97, green: 0.85, blue: 0.70)
    let stands = dark ? Color(red: 0.14, green: 0.17, blue: 0.19) : Color(red: 0.54, green: 0.46, blue: 0.42)
    let turf = dark ? Color(red: 0.025, green: 0.11, blue: 0.13) : Color(red: 0.16, green: 0.32, blue: 0.32)
    let floodlight = dark ? Color(red: 1, green: 0.46, blue: 0.23) : Color(red: 1, green: 0.96, blue: 0.79)
    let lamp = CGPoint(x: size.width * 0.17, y: size.height * 0.18)

    context.fill(bounds, with: .linearGradient(
      Gradient(stops: [
        .init(color: sky, location: 0),
        .init(color: stands, location: 0.41),
        .init(color: turf, location: 0.79)
      ]),
      startPoint: .zero, endPoint: CGPoint(x: size.width * 0.44, y: size.height)
    ))
    context.fill(bounds, with: .radialGradient(
      Gradient(colors: [floodlight.opacity(dark ? 0.73 : 0.92), .clear]),
      center: lamp, startRadius: 0, endRadius: min(size.width, size.height) * 0.64
    ))
    context.fill(bounds, with: .radialGradient(
      Gradient(colors: [Color(red: 1, green: 0.40, blue: 0.21).opacity(dark ? 0.32 : 0.30), .clear]),
      center: CGPoint(x: size.width * 0.90, y: size.height * 0.49),
      startRadius: 0, endRadius: size.width * 0.60
    ))

    var terraces = Path()
    for index in 0..<5 {
      let y = size.height * (0.11 + 0.042 * CGFloat(index))
      terraces.move(to: CGPoint(x: 0, y: y))
      terraces.addQuadCurve(to: CGPoint(x: size.width, y: y - size.height * 0.045),
                            control: CGPoint(x: size.width * 0.52, y: y + size.height * 0.32))
    }
    let ivory = Color(red: 1, green: 0.94, blue: 0.80)
    context.stroke(terraces, with: .color(ivory.opacity(dark ? 0.18 : 0.31)), lineWidth: max(1, radius * 0.011))
    var lamps = Path()
    for index in 0..<5 {
      let bulb = radius * 0.018
      let step = radius * CGFloat(index)
      lamps.addEllipse(in: CGRect(x: lamp.x - 0.24 * radius + 0.10 * step - bulb,
                                 y: lamp.y + 0.026 * step - bulb, width: 2 * bulb, height: 2 * bulb))
    }
    context.fill(lamps, with: .color(ivory))

    var stripes = Path()
    for index in 0..<5 {
      let z = -3.6 + Double(index) * 1.06
      stripes.move(to: ground(-1.08, z))
      stripes.addLine(to: ground(1.08, z))
      stripes.addLine(to: ground(1.08, z + 0.53))
      stripes.addLine(to: ground(-1.08, z + 0.53))
      stripes.closeSubpath()
    }
    context.fill(stripes, with: .color(ivory.opacity(dark ? 0.065 : 0.09)))

    var markings = Path()
    func outline(_ x: Double, from back: Double, to front: Double) {
      markings.move(to: ground(-x, front))
      markings.addLine(to: ground(-x, back))
      markings.addLine(to: ground(x, back))
      markings.addLine(to: ground(x, front))
      markings.closeSubpath()
    }
    outline(1.08, from: -4.5, to: 1.7)
    outline(0.52, from: 1.03, to: 1.7)
    outline(0.25, from: 1.46, to: 1.7)
    markings.move(to: ground(-1.08, 0))
    markings.addLine(to: ground(1.08, 0))
    for (index, point) in Self.circle.enumerated() {
      let position = ground(point.x, point.y)
      if index == 0 { markings.move(to: position) } else { markings.addLine(to: position) }
    }
    markings.closeSubpath()
    context.stroke(markings, with: .linearGradient(
      Gradient(colors: [ivory.opacity(0.11), ivory.opacity(dark ? 0.49 : 0.62)]),
      startPoint: ground(0, -4.5), endPoint: ground(0, 1.7)
    ), lineWidth: max(1, radius * 0.014))
    drawPassLane(in: context)
  }

  private var passLane: (start: CGPoint, bend: CGPoint, end: CGPoint) {
    (ground(-0.81, 1.13), ground(0.07, 0.94), ground(0.86, 0.22))
  }

  private func drawPassLane(in context: GraphicsContext) {
    let (start, bend, end) = passLane
    let heading = atan2(end.y - bend.y, end.x - bend.x)
    let arrowSize = radius * 0.15
    func arrowWing(_ angle: CGFloat) -> CGPoint {
      CGPoint(x: end.x - arrowSize * cos(heading + angle), y: end.y - arrowSize * sin(heading + angle))
    }
    let lane = Path { path in
      path.move(to: start)
      path.addQuadCurve(to: end, control: bend)
      path.move(to: arrowWing(-0.53))
      path.addLine(to: end)
      path.addLine(to: arrowWing(0.53))
    }
    let amber = Color(red: 1, green: 0.70, blue: 0.34)
    context.stroke(lane, with: .color(amber.opacity(0.20)), style: StrokeStyle(
      lineWidth: radius * 0.066, lineCap: .round, lineJoin: .round
    ))
    context.stroke(lane, with: .color(amber), style: StrokeStyle(
      lineWidth: max(1, radius * 0.020), lineCap: .round, lineJoin: .round
    ))
  }

  func drawTactics(in context: GraphicsContext, time: TimeInterval, dark: Bool) {
    let (start, bend, end) = passLane
    let t = CGFloat(time.truncatingRemainder(dividingBy: 2.6) / 2.6)
    let from = max(0, t - 0.20)
    func pointOnLane(_ progress: CGFloat) -> CGPoint {
      let u = 1 - progress
      let a = u * u, b = 2 * u * progress, c = progress * progress
      return CGPoint(x: a * start.x + b * bend.x + c * end.x,
                     y: a * start.y + b * bend.y + c * end.y)
    }
    let pass = pointOnLane(t)
    let midpoint = pointOnLane((from + t) * 0.5)
    let tail = pointOnLane(from)
    let trace = Path { path in
      path.move(to: tail)
      path.addQuadCurve(to: pass, control: CGPoint(x: 2 * midpoint.x - (tail.x + pass.x) * 0.5,
                                                 y: 2 * midpoint.y - (tail.y + pass.y) * 0.5))
    }
    let light = Color(red: 1, green: 0.96, blue: 0.78).opacity(Double(sin(.pi * t)))
    context.stroke(trace, with: .color(light), style: StrokeStyle(lineWidth: radius * 0.045, lineCap: .round))
    let spark = radius * 0.040
    context.fill(Path(ellipseIn: CGRect(x: pass.x - spark, y: pass.y - spark, width: spark * 2, height: spark * 2)),
                 with: .color(light))

    let ice = Color(red: 0.66, green: 0.97, blue: 0.95)
    let ink = Color(red: 0.055, green: 0.21, blue: 0.23)
    let wave = 2 * .pi * time.truncatingRemainder(dividingBy: 4.8) / 4.8
    for defender in Self.defenders {
      let phase = wave + defender.phase
      let marker = ground(defender.x + 0.10 * sin(phase), defender.z + 0.07 * cos(phase))
      let r = radius * 0.082
      pool(in: context, at: marker, width: 0.20, height: 0.13, color: ice.opacity(dark ? 0.29 : 0.17))
      let ring = Path(ellipseIn: CGRect(x: marker.x - r, y: marker.y - r, width: 2 * r, height: 2 * r))
      context.fill(ring, with: .color(ink))
      context.stroke(ring, with: .color(ice), lineWidth: max(1, radius * 0.019))
      let cross = Path { path in
        path.move(to: CGPoint(x: marker.x - r * 0.32, y: marker.y - r * 0.32))
        path.addLine(to: CGPoint(x: marker.x + r * 0.32, y: marker.y + r * 0.32))
        path.move(to: CGPoint(x: marker.x + r * 0.32, y: marker.y - r * 0.32))
        path.addLine(to: CGPoint(x: marker.x - r * 0.32, y: marker.y + r * 0.32))
      }
      context.stroke(cross, with: .color(ice), lineWidth: max(1, radius * 0.012))
    }
  }

  func drawShadow(in context: GraphicsContext, lift: CGFloat, dark: Bool) {
    let height = Double(lift)
    let shadow = dark ? .black : Color(red: 0.34, green: 0.19, blue: 0.13)
    let spill = Color(red: 1, green: 0.72, blue: 0.44)
    pool(in: context, at: ground(0.08, 0.06), width: 1.45, height: 0.35,
         color: spill.opacity((dark ? 0.20 : 0.26) + 0.48 * height))
    pool(in: context, at: ground(0.24 + height * 0.68, 0.16), width: 1.35 + lift * 0.84, height: 0.30 + lift * 0.26,
         color: shadow.opacity((dark ? 0.67 : 0.38) * (1 - 0.78 * height)))
    pool(in: context, at: ground(0.07 + height * 0.38, 0.05), width: 0.72, height: 0.12 + lift * 0.09,
         color: shadow.opacity((dark ? 0.82 : 0.59) * (1 - 1.95 * height)))
  }

  private func pool(in context: GraphicsContext, at point: CGPoint, width: CGFloat, height: CGFloat, color: Color) {
    var field = context
    field.translateBy(x: point.x, y: point.y)
    field.scaleBy(x: radius * width, y: radius * height)
    field.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
      Gradient(colors: [color, color.opacity(0.46), .clear]),
      center: .zero, startRadius: 0, endRadius: 1
    ))
  }
}

private struct KickoffPanel {
  let normal: SIMD3<Double>
  let rim: [SIMD3<Double>]
  let tint: SIMD3<Double>

  // Truncate each icosahedron edge at its thirds, then round all 32 panels onto a unit sphere.
  static let mesh: [Self] = {
    let phi = (1 + sqrt(5.0)) / 2
    let vertices: [SIMD3<Double>] = [
      SIMD3(-1, phi, 0), SIMD3(1, phi, 0), SIMD3(-1, -phi, 0), SIMD3(1, -phi, 0),
      SIMD3(0, -1, phi), SIMD3(0, 1, phi), SIMD3(0, -1, -phi), SIMD3(0, 1, -phi),
      SIMD3(phi, 0, -1), SIMD3(phi, 0, 1), SIMD3(-phi, 0, -1), SIMD3(-phi, 0, 1)
    ]
    let faces: [SIMD3<Int>] = [
      SIMD3(0, 11, 5), SIMD3(0, 5, 1), SIMD3(0, 1, 7), SIMD3(0, 7, 10), SIMD3(0, 10, 11),
      SIMD3(1, 5, 9), SIMD3(5, 11, 4), SIMD3(11, 10, 2), SIMD3(10, 7, 6), SIMD3(7, 1, 8),
      SIMD3(3, 9, 4), SIMD3(3, 4, 2), SIMD3(3, 2, 6), SIMD3(3, 6, 8), SIMD3(3, 8, 9),
      SIMD3(4, 9, 5), SIMD3(2, 4, 11), SIMD3(6, 2, 10), SIMD3(8, 6, 7), SIMD3(9, 8, 1)
    ]
    func cut(_ origin: SIMD3<Double>, _ neighbor: SIMD3<Double>) -> SIMD3<Double> {
      (2 * origin + neighbor) / 3
    }
    func panel(_ corners: [SIMD3<Double>], facing normal: SIMD3<Double>, tint: SIMD3<Double>) -> Self {
      let rim = corners.indices.flatMap { index in
        let a = corners[index], b = corners[(index + 1) % corners.count]
        return (0..<10).map { step in simd_normalize(a + (b - a) * (Double(step) / 10)) }
      }
      return Self(normal: simd_normalize(normal), rim: rim, tint: tint)
    }
    let hexagons = faces.map { face in
      let a = vertices[face.x], b = vertices[face.y], c = vertices[face.z]
      return panel([cut(a, b), cut(b, a), cut(b, c), cut(c, b), cut(c, a), cut(a, c)],
                   facing: a + b + c, tint: SIMD3(1, 0.970, 0.901))
    }
    let pentagons = vertices.enumerated().map { index, vertex in
      let normal = simd_normalize(vertex)
      let east = simd_normalize(simd_cross(normal, SIMD3(0, 0, 1)))
      let north = simd_cross(normal, east)
      func bearing(_ point: SIMD3<Double>) -> Double {
        atan2(simd_dot(point, north), simd_dot(point, east))
      }
      let neighbors = vertices.filter { abs(simd_length_squared($0 - vertex) - 4) < 0.001 }
      assert(neighbors.count == 5, "An icosahedron vertex must meet five edges.")
      let corners = neighbors.sorted { bearing($0) < bearing($1) }.map { cut(vertex, $0) }
      let tint = index == 9 || index == 10 ? SIMD3(1, 0.388, 0.278) : SIMD3(0.30, 0.278, 0.253)
      return panel(corners, facing: vertex, tint: tint)
    }
    return hexagons + pentagons
  }()
}
