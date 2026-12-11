import SwiftUI

struct DrillSetupDiagram: View {
  let drill: DrillID
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var revealed = false

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      if let measurement {
        Text(measurement)
          .font(.footnote.weight(.semibold).monospacedDigit())
          .foregroundStyle(AeroTheme.paper)
      }
      CourseMap(drill: drill, progress: revealed || reduceMotion ? 1 : 0)
        .frame(height: 104)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      RoundedRectangle(cornerRadius: 22)
        .fill(AeroTheme.ink.gradient)
        .overlay {
          RoundedRectangle(cornerRadius: 22).strokeBorder(AeroTheme.paper.opacity(0.16))
        }
    }
    .accessibilityHidden(true) // Equipment and instructions provide the same information as text.
    .animation(reduceMotion ? nil : .smooth(duration: 0.65), value: revealed)
    .onScrollVisibilityChange(threshold: 0.4) { visible in
      if visible { revealed = true }
    }
  }

  private var measurement: LocalizedStringKey? {
    switch drill {
    case .sprint10: "10 m"
    case .sprint20: "20 m"
    case .coneSlalom, .weakFootSlalom: "2 m between cones"
    case .firstTouch: "5 yd × 5 yd"
    case .longPass: "30–40 yd"
    case .wallPassing, .weakFootWallPassing: "5 m"
    case .targetShooting: "16.4 m"
    case .mile: "1 mi"
    case .juggling: nil
    }
  }
}

@Animatable
private struct CourseMap: View {
  @AnimatableIgnored var drill: DrillID
  var progress: CGFloat

  var body: some View {
    let paper = AeroTheme.paper
    let route = AeroTheme.actionFill
    Canvas { context, size in
      let lines = paper.opacity(0.38)
      let width = size.width
      let height = size.height
      func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: width * x, y: height * y) }
      func stroke(_ path: Path, dashed: Bool = false) {
        context.stroke(path, with: .color(lines), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: dashed ? [4, 5] : []))
      }
      func dot(_ center: CGPoint, radius: CGFloat = 4) {
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)), with: .color(paper))
      }
      func segment(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { path in
          path.move(to: a)
          path.addLine(to: b)
        }
      }
      func run(_ path: Path) {
        context.stroke(path.trimmedPath(from: 0, to: progress), with: .color(route), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
      }
      func triangle(_ center: CGPoint) {
        let cone = Path { path in
          path.move(to: CGPoint(x: center.x, y: center.y - 5))
          path.addLine(to: CGPoint(x: center.x + 5, y: center.y + 4))
          path.addLine(to: CGPoint(x: center.x - 5, y: center.y + 4))
          path.closeSubpath()
        }
        context.fill(cone, with: .color(paper))
      }
      func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: width * x, y: height * y, width: width * w, height: height * h)
      }

      switch drill {
      case .sprint10, .sprint20:
        for y in [0.24, 0.50, 0.76] { stroke(segment(point(0.10, y), point(0.90, y)), dashed: y == 0.50) }
        for x in [0.13, 0.87] { stroke(segment(point(x, 0.14), point(x, 0.86))) }
        dot(point(0.13, 0.50))
        run(segment(point(0.13, 0.50), point(0.87, 0.50)))
      case .coneSlalom, .weakFootSlalom:
        stroke(segment(point(0.06, 0.50), point(0.94, 0.50)), dashed: true)
        var path = Path()
        path.move(to: point(0.05, 0.50))
        for index in 0..<6 {
          let x = 0.13 + 0.148 * CGFloat(index)
          triangle(point(x, 0.50))
          path.addQuadCurve(to: point(x + 0.074, 0.50), control: point(x, index.isMultiple(of: 2) ? 0.05 : 0.95))
        }
        run(path)
      case .firstTouch:
        let side = min(width * 0.36, height * 0.70)
        let square = CGRect(x: (width - side) / 2, y: height * 0.12, width: side, height: side)
        stroke(Path(square), dashed: true)
        for x in [square.minX, square.maxX] {
          for y in [square.minY, square.maxY] { triangle(CGPoint(x: x, y: y)) }
        }
        let center = CGPoint(x: square.midX, y: square.midY)
        run(segment(CGPoint(x: square.midX, y: square.maxY + 10), center))
        for x in [square.minX, square.maxX] {
          run(segment(center, CGPoint(x: x, y: square.minY)).trimmedPath(from: 0.08, to: 0.82))
        }
        dot(center)
      case .longPass:
        let center = point(0.79, 0.52)
        for r in [13.0, 26.0, 39.0] {
          stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)), dashed: r != 13)
        }
        let path = Path { path in
          path.move(to: point(0.11, 0.74))
          path.addQuadCurve(to: center, control: point(0.45, 0.03))
        }
        run(path)
        dot(point(0.11, 0.74))
      case .wallPassing, .weakFootWallPassing:
        stroke(segment(point(0.80, 0.11), point(0.80, 0.89)))
        context.fill(Path(box(0.80, 0.32, 0.025, 0.36)), with: .color(paper))
        run(segment(point(0.15, 0.50), point(0.80, 0.50)))
        dot(point(0.15, 0.50))
      case .targetShooting:
        let goal = box(0.23, 0.08, 0.54, 0.33)
        stroke(Path(roundedRect: goal, cornerRadius: 3))
        stroke(segment(point(0.23, 0.24), point(0.77, 0.24)), dashed: true)
        run(segment(point(0.50, 0.85), point(0.68, 0.16)))
        dot(point(0.50, 0.85))
      case .mile:
        let track = box(0.10, 0.08, 0.80, 0.84)
        let path = Path(roundedRect: track.insetBy(dx: 6, dy: 6), cornerRadius: track.height / 2 - 6)
        stroke(Path(roundedRect: track, cornerRadius: track.height / 2))
        stroke(Path(roundedRect: track.insetBy(dx: 12, dy: 12), cornerRadius: track.height / 2 - 12))
        run(path)
      case .juggling:
        stroke(segment(point(0.23, 0.79), point(0.77, 0.79)), dashed: true)
        let path = Path { path in
          path.move(to: point(0.30, 0.73))
          path.addQuadCurve(to: point(0.50, 0.73), control: point(0.40, -0.07))
          path.addQuadCurve(to: point(0.70, 0.73), control: point(0.60, -0.07))
        }
        run(path)
        dot(point(0.50, 0.73))
      }
    }
  }
}
