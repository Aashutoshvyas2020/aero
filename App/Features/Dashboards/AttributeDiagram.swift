import SwiftUI

struct AttributeDiagram: View {
  let scores: [Attribute: Int]

  private struct Axis {
    let attribute: Attribute
    let direction: CGPoint
  }

  private static let axes: [Axis] = {
    let attributes = Attribute.allCases
    return attributes.enumerated().map { index, attribute in
      let angle = 2 * Double.pi * Double(index) / Double(attributes.count) - .pi / 2
      return Axis(attribute: attribute, direction: CGPoint(x: cos(angle), y: sin(angle)))
    }
  }()

  var body: some View {
    let axes = Self.axes
    let border = AeroTheme.border
    let muted = AeroTheme.muted
    let accent = AeroTheme.accent
    let surface = AeroTheme.surface
    Canvas { context, size in
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      let radius = max(0, min(center.x, center.y) - 28)
      func point(on axis: Axis, at distance: CGFloat) -> CGPoint {
        CGPoint(x: center.x + axis.direction.x * distance, y: center.y + axis.direction.y * distance)
      }

      var rings = Path()
      for step in 1...4 {
        let distance = radius * CGFloat(step) / 4
        for (index, axis) in axes.enumerated() {
          let vertex = point(on: axis, at: distance)
          if index == 0 { rings.move(to: vertex) } else { rings.addLine(to: vertex) }
        }
        rings.closeSubpath()
      }

      var spokes = Path()
      for axis in axes {
        spokes.move(to: center)
        spokes.addLine(to: point(on: axis, at: radius))
      }
      context.stroke(rings, with: .color(border.opacity(0.65)), lineWidth: 1)
      context.stroke(spokes, with: .color(border.opacity(0.68)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))

      // A closed profile would imply measurements on all six axes.
      let isComplete = scores.count == axes.count
      var series = Path()
      var markers = Path()
      for (index, axis) in axes.enumerated() {
        let score = scores[axis.attribute]
        context.draw(
          Text(axis.attribute.code)
            .font(.caption.monospaced().weight(score == nil ? .medium : .bold))
            .foregroundStyle(score == nil ? muted : accent),
          at: point(on: axis, at: radius + 17)
        )
        guard let score else { continue }
        let vertex = point(on: axis, at: radius * CGFloat(score) / 99)
        if isComplete {
          if index == 0 { series.move(to: vertex) } else { series.addLine(to: vertex) }
        } else {
          series.move(to: center)
          series.addLine(to: vertex)
        }
        markers.addEllipse(in: CGRect(x: vertex.x - 4, y: vertex.y - 4, width: 8, height: 8))
      }
      if isComplete {
        series.closeSubpath()
        context.fill(series, with: .color(accent.opacity(0.16)))
      }
      context.stroke(series, with: .color(accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      context.fill(markers, with: .color(accent))
      context.stroke(markers, with: .color(surface), lineWidth: 1.5)
    }
    .aspectRatio(1.45, contentMode: .fit)
    .frame(maxWidth: 360)
    .frame(maxWidth: .infinity)
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    .accessibilityHidden(true)
  }
}
