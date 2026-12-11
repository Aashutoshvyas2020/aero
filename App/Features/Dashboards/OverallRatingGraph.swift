import SwiftUI

struct OverallRatingGraph: View {
  let score: Int?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        RatingReadout(score: score)
          .fixedSize(horizontal: true, vertical: false)
        RatingDial(value: Double(score ?? 0), isRated: score != nil)
          .animation(reduceMotion ? nil : .smooth(duration: 0.34), value: score)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
      VStack(alignment: .leading, spacing: 10) {
        RatingReadout(score: score)
        RatingDial(value: Double(score ?? 0), isRated: score != nil)
          .animation(reduceMotion ? nil : .smooth(duration: 0.34), value: score)
          .frame(maxWidth: .infinity)
      }
    }
    .padding(AeroTheme.cardInset)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      let panel = RoundedRectangle(cornerRadius: AeroTheme.cardRadius)
      panel.fill(score == nil ? AeroTheme.elevated : AeroTheme.ink)
        .overlay {
          if score != nil {
            panel.fill(.radialGradient(
              colors: [AeroTheme.actionFill.opacity(0.16), .clear],
              center: .topTrailing, startRadius: 0, endRadius: 200
            ))
          }
        }
        .overlay {
          if score == nil {
            panel.strokeBorder(AeroTheme.border.opacity(0.55))
          } else {
            panel.strokeBorder(.linearGradient(
              colors: [AeroTheme.paper.opacity(0.25), AeroTheme.paper.opacity(0.08)],
              startPoint: .topTrailing, endPoint: .bottomLeading
            ))
          }
        }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Estimated overall rating")
    .accessibilityValue(score.map { Text("\($0) on a scale from 0 to 99") } ?? Text("Not rated"))
    .accessibilityAddTraits(.isHeader)
  }
}

private struct RatingReadout: View {
  let score: Int?
  @ScaledMetric(relativeTo: .largeTitle) private var scoreSize = 64.0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text("ESTIMATED OVR")
        .font(.caption2.weight(.bold))
        .tracking(1.1)
        .foregroundStyle(score == nil ? AeroTheme.muted : AeroTheme.paper.opacity(0.78))
        .fixedSize(horizontal: false, vertical: true)
      if let score {
        Text(score, format: .number)
          .font(.system(size: scoreSize, weight: .black).monospacedDigit())
          .tracking(-2)
          .foregroundStyle(AeroTheme.paper)
          .contentTransition(reduceMotion ? .identity : .numericText(value: Double(score)))
          .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: score)
      } else {
        Text("Not rated")
          .font(.title2.weight(.semibold))
          .foregroundStyle(AeroTheme.text)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

@Animatable
private struct RatingDial: View {
  var value: Double
  @AnimatableIgnored var isRated: Bool

  var body: some View {
    let markings = isRated ? AeroTheme.paper : AeroTheme.muted
    let accent = AeroTheme.actionFill
    VStack(spacing: 1) {
      Canvas { context, size in
        let start = 150.0
        let sweep = 240.0
        let center = CGPoint(x: size.width / 2, y: size.width / 2)
        let radius = center.x - 7

        func point(at angle: Double, radius: CGFloat) -> CGPoint {
          let radians = CGFloat(angle * .pi / 180)
          return CGPoint(x: center.x + cos(radians) * radius, y: center.y + sin(radians) * radius)
        }

        func arc(to angle: Double) -> Path {
          Path { path in
            path.addArc(center: center, radius: radius, startAngle: .degrees(start),
                        endAngle: .degrees(angle), clockwise: false)
          }
        }

        let track = arc(to: start + sweep)
        context.stroke(track, with: .color(markings.opacity(0.09)), style: StrokeStyle(lineWidth: 9, lineCap: .round))
        context.stroke(track, with: .color(markings.opacity(0.18)), style: StrokeStyle(lineWidth: 5, lineCap: .round))

        var minorTicks = Path()
        var majorTicks = Path()
        for index in 0...33 {
          let angle = start + sweep * Double(index) / 33
          let outer = point(at: angle, radius: radius - 9)
          if index.isMultiple(of: 11) {
            majorTicks.move(to: outer)
            majorTicks.addLine(to: point(at: angle, radius: radius - 17))
          } else {
            minorTicks.move(to: outer)
            minorTicks.addLine(to: point(at: angle, radius: radius - 13))
          }
        }
        context.stroke(minorTicks, with: .color(markings.opacity(0.38)), lineWidth: 0.75)
        context.stroke(majorTicks, with: .color(markings.opacity(0.75)), lineWidth: 1.25)

        if isRated {
          let value = min(99, max(0, value))
          let end = start + sweep * value / 99
          if value > 0 {
            let progress = arc(to: end)
            context.stroke(progress, with: .color(accent.opacity(0.22)), lineWidth: 11)
            context.stroke(progress, with: .color(accent), lineWidth: 5)
            context.stroke(progress, with: .color(AeroTheme.paper.opacity(0.35)), lineWidth: 1)
          }
          let mark = point(at: end, radius: radius)
          let tip = point(at: end, radius: radius - 21)
          let needle = Path { path in
            path.move(to: center)
            path.addLine(to: tip)
          }
          context.stroke(
            needle,
            with: .linearGradient(
              Gradient(colors: [AeroTheme.paper.opacity(0.38), AeroTheme.paper]),
              startPoint: center, endPoint: tip
            ),
            style: StrokeStyle(lineWidth: 1.75, lineCap: .round)
          )
          let hub = Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6))
          context.fill(hub, with: .color(AeroTheme.ink))
          context.stroke(hub, with: .color(AeroTheme.paper.opacity(0.8)), lineWidth: 1)
          let cap = Path(ellipseIn: CGRect(x: mark.x - 3.5, y: mark.y - 3.5, width: 7, height: 7))
          context.fill(cap, with: .color(value == 0 ? AeroTheme.ink : AeroTheme.paper))
          context.stroke(cap, with: .color(accent), lineWidth: 1.5)
        }
      }
      .frame(height: 116)

      HStack(spacing: 0) {
        Text(0, format: .number)
        Spacer(minLength: 0)
        Text(99, format: .number)
      }
      .font(.caption2.weight(.semibold).monospacedDigit())
      .foregroundStyle(markings)
      .padding(.horizontal, 12)
      .environment(\.layoutDirection, .leftToRight)
    }
    .frame(width: 150)
    .accessibilityHidden(true)
  }
}
