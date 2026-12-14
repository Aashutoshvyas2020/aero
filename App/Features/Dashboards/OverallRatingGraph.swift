import SwiftUI

struct OverallRatingGraph: View {
  let rating: AeroRating
  let change: Int?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 172

  var body: some View {
    let best = rating.rankings.first
    let score = rating.selectedRating ?? best?.score.displayed
    let title = score == nil ? "Assessments" : rating.selectedRating == nil ? "Best fit · \(best?.role.rawValue ?? "")" : "Overall rating"
    let value = score ?? rating.records.count
    let maximum = score == nil ? DrillID.allCases.count : 99
    let diameter = min(size, 232)
    VStack(spacing: 10) {
      ZStack {
        Circle().fill(AeroTheme.surface)
          .shadow(color: AeroTheme.ink.opacity(0.14), radius: 18, y: 10)
        Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
        AeroRing(progress: Double(value) / Double(maximum), tint: AeroTheme.actionFill, lineWidth: 12)
          .padding(8)
        Circle().strokeBorder(AeroTheme.muted.opacity(0.25), style: StrokeStyle(lineWidth: 4, dash: [1, 5]))
          .padding(25)
        VStack(spacing: -2) {
          Text(value, format: .number)
            .font(.system(size: diameter * 0.35, weight: .bold, design: .rounded).monospacedDigit())
            .tracking(-2)
            .contentTransition(.numericText(value: Double(value)))
          Text(score == nil ? "of \(maximum) drills" : "Est. OVR")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AeroTheme.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .frame(width: diameter * 0.60)
      }
      .frame(width: diameter, height: diameter)
      .animation(reduceMotion ? nil : .spring(duration: 0.45), value: value)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(title))
      .accessibilityValue(Text("\(value) of \(maximum)"))
      Group {
        if let change {
          Text("\(change, format: .number.sign(strategy: .always(includingZero: false))) OVR in 30 days")
        } else if score != nil {
          Text(rating.selectedRating == nil ? "\(title)" : "\(rating.snapshot.position?.title ?? title) · All drills measured")
        } else {
          Text(value == 0 ? "Complete a drill to get started" : "\(maximum - value) to go for your position ratings")
        }
      }
      .font(.footnote.weight(.semibold))
      .multilineTextAlignment(.center)
      .padding(.horizontal, 14)
      .padding(.vertical, 7)
      .background(AeroTheme.surface.opacity(0.92), in: .capsule)
    }
    .frame(maxWidth: .infinity)
  }
}

/// The field is drawn at the actual width so the half-way line always meets the ring.
struct HomePitch: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let dark = scheme == .dark
    ZStack {
      LinearGradient(colors: dark ? [AeroTheme.background, Color(red: 0.32, green: 0.17, blue: 0.16), AeroTheme.background] : [Color(red: 0.87, green: 0.90, blue: 0.97), Color(red: 1, green: 0.83, blue: 0.70), AeroTheme.background], startPoint: .top, endPoint: .bottom)
      RadialGradient(colors: [AeroTheme.actionFill.opacity(dark ? 0.23 : 0.35), .clear], center: .init(x: 0.85, y: 0.52), startRadius: 5, endRadius: 235)
      Canvas { context, size in
        let w = size.width, h = size.height, horizon = h * 0.56
        let field = Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon))
        context.fill(field, with: .linearGradient(Gradient(colors: [AeroTheme.ink.opacity(0.14), AeroTheme.background]), startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
        for i in stride(from: -6, through: 6, by: 2) {
          let x = CGFloat(i)
          var stripe = Path()
          stripe.move(to: CGPoint(x: w * (0.5 + x / 12), y: horizon))
          stripe.addLine(to: CGPoint(x: w * (0.5 + (x + 1) / 12), y: horizon))
          stripe.addLine(to: CGPoint(x: w * (0.5 + (x + 1) / 4), y: h))
          stripe.addLine(to: CGPoint(x: w * (0.5 + x / 4), y: h))
          stripe.closeSubpath()
          context.fill(stripe, with: .color(.white.opacity(0.08)))
        }
        var lines = Path()
        lines.move(to: CGPoint(x: 0, y: horizon))
        lines.addLine(to: CGPoint(x: w, y: horizon))
        lines.move(to: CGPoint(x: w / 2, y: horizon))
        lines.addLine(to: CGPoint(x: w / 2, y: h))
        lines.addEllipse(in: CGRect(x: 0.17 * w, y: horizon + 0.06 * h, width: 0.66 * w, height: 0.20 * h))
        context.stroke(lines, with: .color(.white.opacity(dark ? 0.25 : 0.52)), lineWidth: 1.5)
      }
    }
    .mask(LinearGradient(stops: [.init(color: .black, location: 0.69), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
