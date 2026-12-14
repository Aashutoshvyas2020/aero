import SwiftUI

struct PositionDetailView: View {
  let role: PositionRole
  let rating: AeroRating

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.colorScheme) private var scheme
  private var positive: Color {
    scheme == .dark ? .mint : Color(red: 0.04, green: 0.42, blue: 0.33)
  }

  private var impacts: [AttributeImpact] { rating.impacts(for: role) }
  private var measuredImpacts: [AttributeImpact] { impacts.filter { $0.score != nil } }
  private var score: Int? { rating.rankings.first { $0.role == role }?.score.displayed }

  private var preferredComparison: String {
    guard let preferred = rating.snapshot.position else { return "No preferred position set." }
    guard let preferredRole = preferred.role else {
      return "Preferred: Goalkeeper. These drills don’t assess goalkeeping."
    }
    if preferredRole == role { return "Your preferred role" }
    guard let preferredFit = rating.rankings.first(where: { $0.role == preferredRole })?.score.displayed,
          let roleFit = score else {
      return "Preferred: \(preferredRole.title) · Complete all 11 drills to compare"
    }
    let difference = abs(roleFit - preferredFit)
    if difference == 0 { return "Tied with your preferred role · \(preferredFit)" }
    return "\(preferredRole.title) \(preferredFit) · \(difference) point\(difference == 1 ? "" : "s") \(roleFit > preferredFit ? "higher" : "lower") here"
  }

  private var strengthLeaders: [AttributeImpact] {
    let values = measuredImpacts.compactMap { impact in impact.contribution.map { (impact, $0) } }
    guard let best = values.map(\.1).max(), best > 0 else { return [] }
    return values.filter { abs($0.1 - best) < 1e-9 }.map(\.0)
  }

  private var limitationLeaders: [AttributeImpact] {
    let values = measuredImpacts.compactMap { impact -> (AttributeImpact, Double)? in
      guard let score = impact.score, score.raw < 99 else { return nil }
      return impact.opportunity.map { (impact, $0) }
    }
    guard let biggest = values.map(\.1).max(), biggest > 0 else { return [] }
    return values.filter { abs($0.1 - biggest) < 1e-9 }.map(\.0)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        summaryCard
        roleContext.aeroCard()
        fitInsights.aeroCard()
        recommendations
        methodology.aeroCard()
      }
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.top, 12)
      .padding(.bottom, 28)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .foregroundStyle(AeroTheme.text)
    .navigationTitle(role.title)
    .navigationBarTitleDisplayMode(.inline)
  }

  private var summaryCard: some View {
    VStack(spacing: 18) {
      let layout = typeSize >= .xxLarge
        ? AnyLayout(VStackLayout(spacing: 18))
        : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
      layout {
        VStack(alignment: .leading, spacing: 4) {
          Text("POSITION FIT")
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(AeroTheme.muted)
          HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(score.map(String.init) ?? "—")
              .font(.system(size: 58, weight: .bold, design: .rounded).monospacedDigit())
              .contentTransition(.numericText())
              .accessibilityLabel(score.map { "Overall fit \($0) out of 99" } ?? "Provisional fit")
            Text("OVR")
              .font(.caption.weight(.bold))
              .tracking(0.8)
              .foregroundStyle(AeroTheme.muted)
          }
          Text(score == nil ? "Provisional · \(rating.records.count) of 11 drills" : "Estimated overall fit")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(AeroTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        PositionPitch(role: role)
          .frame(width: 170, height: 112)
          .accessibilityLabel("Pitch map showing \(role.title) position\(role.positions.count > 1 ? "s" : "")")
      }

      HStack(alignment: .top, spacing: 12) {
        RoundedRectangle(cornerRadius: 2)
          .fill(AeroTheme.actionFill)
          .frame(width: 4)
        VStack(alignment: .leading, spacing: 3) {
          Text("Compared with preferred")
            .font(.caption.weight(.semibold))
            .foregroundStyle(AeroTheme.muted)
          Text(preferredComparison)
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.top, 14)
      .overlay(alignment: .top) {
        Rectangle().fill(AeroTheme.border).frame(height: 1)
      }
    }
    .aeroCard()
    .accessibilityElement(children: .contain)
  }

  private var roleContext: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionEyebrow("ROLE SNAPSHOT")
      Text(contextLine)
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
      if role.positions.count > 1 {
        Text("Left and right share one score; drills don’t distinguish sides.")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
      }
    }
  }

  private var contextLine: String {
    switch role {
    case .striker: "Lead the line: attack the box, finish chances, and threaten space behind the defence."
    case .forward: "Link the front line: combine between defenders, create openings, and arrive to finish."
    case .winger: "Stretch the pitch wide: beat pressure, carry forward at pace, and create or finish chances."
    case .attackingMidfield: "Connect midfield to attack: find pockets, combine quickly, and create chances near goal."
    case .midfield: "Support both phases: receive and circulate the ball, connect play, and contribute across the pitch."
    case .defensiveMidfield: "Screen the back line and help progress possession through the middle."
    case .wideMidfield: "Offer width and link play: carry forward, support combinations, and cover the flank."
    case .fullback: "Cover the flank: support wide progression and recover quickly."
    case .wingback: "Work the full flank: provide width in attack and recover into defence."
    case .centerBack: "Anchor the back line: support build-up and protect central space."
    }
  }

  private var fitInsights: some View {
    VStack(alignment: .leading, spacing: 16) {
      sectionEyebrow("WHAT SHAPES YOUR FIT")

      if measuredImpacts.isEmpty {
        Text("Complete a drill to see what already supports this role and where to focus.")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        insightGroup(
          title: "What’s working",
          symbol: "arrow.up.right",
          tint: positive,
          impacts: strengthLeaders,
          message: strengthLeaders.isEmpty ? "Your scores are building a baseline." : nil
        )
        if !limitationLeaders.isEmpty {
          insightGroup(
            title: "A useful next focus",
            symbol: "scope",
            tint: AeroTheme.accent,
            impacts: limitationLeaders,
            message: nil
          )
        } else if measuredImpacts.allSatisfy({ ($0.score?.raw ?? 0) >= 99 }) {
          insightGroup(
            title: "A useful next focus",
            symbol: "checkmark",
            tint: positive,
            impacts: [],
            message: "Every measured attribute is at the current scale’s maximum."
          )
        }
      }

      if score == nil {
        Text("Provisional fit uses completed drills only; — means untested.")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
      }

      DisclosureGroup {
        VStack(spacing: 0) {
          HStack {
            Text("Attribute")
            Spacer(minLength: 8)
            Text("Score").frame(width: 42, alignment: .trailing)
            Text("Weight").frame(width: 66, alignment: .trailing)
            Text("Points").frame(width: 54, alignment: .trailing)
          }
          .font(.caption.weight(.semibold))
          .foregroundStyle(AeroTheme.muted)
          .padding(.vertical, 10)

          ForEach(impacts.sorted { $0.weight > $1.weight }) { impact in
            HStack(spacing: 7) {
              Circle().fill(impact.attribute.tint).frame(width: 7, height: 7)
              Text(impact.attribute.title)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
              Text(impact.score.map { String($0.displayed) } ?? "—")
                .frame(width: 42, alignment: .trailing)
              Text(impact.weight, format: .percent.precision(.fractionLength(0...1)))
                .frame(width: 66, alignment: .trailing)
              Text(impact.contribution.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—")
                .frame(width: 54, alignment: .trailing)
            }
            .font(.caption.monospacedDigit())
            .padding(.vertical, 10)
            .overlay(alignment: .top) { Rectangle().fill(AeroTheme.border).frame(height: 1) }
            .accessibilityElement(children: .combine)
          }
        }
        .padding(.top, 4)
        Text("Weighted points add to the fit before it is rounded down. Weights stay exact.")
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, 8)
      } label: {
        Text("Score and weight details")
          .font(.subheadline.weight(.semibold))
      }
      .tint(AeroTheme.text)
    }
  }

  private func sectionEyebrow(_ title: String) -> some View {
    Text(title)
      .font(.caption.weight(.bold))
      .tracking(1)
      .foregroundStyle(AeroTheme.muted)
  }

  private func insightGroup(
    title: String,
    symbol: String,
    tint: Color,
    impacts: [AttributeImpact],
    message: String?
  ) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Label(title, systemImage: symbol)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(tint)
      if let message {
        Text(message)
          .font(.subheadline)
          .foregroundStyle(AeroTheme.text)
          .fixedSize(horizontal: false, vertical: true)
      }
      ForEach(impacts) { impact in
        HStack(alignment: .top, spacing: 9) {
          Circle().fill(impact.attribute.tint).frame(width: 8, height: 8).padding(.top, 5)
          VStack(alignment: .leading, spacing: 2) {
            Text(coachingLine(for: impact, asStrength: title == "What’s working"))
              .font(.subheadline)
              .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
              Text("\(impact.attribute.title) · \(impact.score?.displayed ?? 0)")
              Text("· \(impact.weight, format: .percent.precision(.fractionLength(0...1))) of this role")
            }
            .font(.caption)
            .foregroundStyle(AeroTheme.muted)
          }
          Spacer(minLength: 0)
        }
      }
    }
  }

  private func coachingLine(for impact: AttributeImpact, asStrength: Bool) -> String {
    let attribute = impact.attribute
    return if asStrength {
      switch attribute {
      case .passing: "Your passing helps keep the move flowing."
      case .shooting: "Your finishing gives this role a threat in front of goal."
      case .ballControl: "Your close control helps you keep the ball under pressure."
      case .speed: "Your pace helps you cover ground and threaten space."
      case .weakFoot: "Your weaker foot gives you more ways to play."
      case .physical: "Your mile time shows endurance for repeated runs."
      }
    } else {
      switch attribute {
      case .passing: "Build cleaner passes to help this role connect play."
      case .shooting: "Sharpen your finishing to make chances count."
      case .ballControl: "Work on first touch to stay composed under pressure."
      case .speed: "Develop pace to reach space sooner."
      case .weakFoot: "Train your weaker foot to open more options."
      case .physical: "Work on your mile pace to build endurance."
      }
    }
  }

  private var recommendations: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionEyebrow("NEXT TRAINING")
      RecommendedDrillList(drills: TrainingRecommendationEngine.plan(for: rating, target: role, limit: 3))
    }
    .aeroCard()
  }

  private var methodology: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text("About this estimate").font(.headline)
      Text("Central Midfielder follows a checked scoring sequence; other role weights are estimates. Reference drills target ages 16–17, and the mile reflects endurance. Aero measures fitness attributes, not match performance.")
        .font(.caption)
        .foregroundStyle(AeroTheme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

private struct PositionPitch: View {
  let role: PositionRole

  private var y: CGFloat {
    switch role {
    case .striker, .forward: 0.17
    case .winger: 0.23
    case .attackingMidfield: 0.34
    case .midfield: 0.49
    case .defensiveMidfield: 0.61
    case .wideMidfield: 0.42
    case .fullback, .wingback: 0.76
    case .centerBack: 0.81
    }
  }

  private var xPositions: [CGFloat] {
    switch role {
    case .winger, .wideMidfield, .fullback, .wingback: [0.2, 0.8]
    case .centerBack: [0.42, 0.58]
    default: [0.5]
    }
  }

  var body: some View {
    Canvas { context, size in
      let rect = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
      let line = AeroTheme.paper.opacity(0.55)
      let pitch = Path(roundedRect: rect, cornerRadius: 10)
      context.fill(pitch, with: .color(AeroTheme.ink))
      context.stroke(pitch, with: .color(line), lineWidth: 1)
      var halfway = Path()
      halfway.move(to: CGPoint(x: rect.minX, y: rect.midY))
      halfway.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
      context.stroke(halfway, with: .color(line), lineWidth: 1)
      let circleRect = CGRect(x: rect.midX - rect.height * 0.13, y: rect.midY - rect.height * 0.13,
                              width: rect.height * 0.26, height: rect.height * 0.26)
      context.stroke(Path(ellipseIn: circleRect), with: .color(line), lineWidth: 1)
      for y in [rect.minY, rect.maxY] {
        let box = CGRect(x: rect.midX - rect.width * 0.17,
                         y: y == rect.minY ? rect.minY : rect.maxY - rect.height * 0.18,
                         width: rect.width * 0.34, height: rect.height * 0.18)
        context.stroke(Path(box), with: .color(line), lineWidth: 1)
      }
      for x in xPositions {
        let point = CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        let marker = CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12)
        context.fill(Path(ellipseIn: marker.insetBy(dx: -2, dy: -2)), with: .color(AeroTheme.ink))
        context.fill(Path(ellipseIn: marker), with: .color(AeroTheme.actionFill))
        context.stroke(Path(ellipseIn: marker), with: .color(AeroTheme.paper), lineWidth: 1.5)
      }
    }
  }
}

