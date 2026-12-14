import SwiftUI

struct RecommendedTrainingView: View {
  let plan: [RecommendedDrill]
  let inProgress: Bool
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(spacing: 14) {
        Image(systemName: "play.fill")
          .font(.headline)
          .foregroundStyle(AeroTheme.ink)
          .frame(width: 46, height: 46)
          .background(AeroTheme.actionFill, in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(inProgress ? "Resume Training" : plan.isEmpty ? "Weekly Training" : "Recommended Training")
            .font(.headline)
          if inProgress {
            Text("Continue where you left off").font(.footnote).foregroundStyle(AeroTheme.muted)
          } else if let first = plan.first, let drill = DashboardCatalog.byID[first.id] {
            Text(plan.count == 1 ? drill.title : "\(plan.count) drills · \(drill.title) first")
              .font(.footnote)
              .foregroundStyle(AeroTheme.muted)
          } else {
            Text("Review your schedule and equipment").font(.footnote).foregroundStyle(AeroTheme.muted)
          }
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.footnote.bold()).accessibilityHidden(true)
      }
      .aeroCard()
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }
}

struct RecommendedDrillList: View {
  let drills: [RecommendedDrill]

  var body: some View {
    ForEach(drills) { item in
      if let drill = DashboardCatalog.byID[item.id] {
        Divider()
        NavigationLink(value: drill.id) {
          VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text(drill.title).font(.headline)
              Spacer(minLength: 0)
              Image(systemName: "arrow.forward")
                .font(.subheadline)
                .foregroundStyle(AeroTheme.muted)
                .accessibilityHidden(true)
            }
            Text(item.reason)
              .font(.subheadline)
              .foregroundStyle(AeroTheme.muted)
            if let best = item.best {
              let value = result(best, drill: drill)
              if let goal = item.goal, !item.repeatBest {
                Text("Best \(value)  →  Try \(result(goal, drill: drill))")
              } else {
                Text("Match your best: \(value)")
              }
            }
            if let method = item.method { Text("Use \(method.title.lowercased()) sprints") }
          }
          .font(.footnote.weight(.semibold).monospacedDigit())
          .foregroundStyle(AeroTheme.text)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
          .padding(.vertical, 3)
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
      }
    }
  }

  private func result(_ value: Double, drill: DrillDefinition) -> String {
    "\(drill.formattedResult(value)) \(drill.unit)"
  }
}

extension RecommendedDrill {
  var reason: String {
    let skill = attribute.title
    if best == nil {
      if let role { return "Measure \(skill.lowercased()) for your \(role.title) estimate." }
      return "Add a missing result for \(skill.lowercased())."
    }
    if goal == nil { return "Keep \(skill.lowercased()) sharp. You’ve reached this drill’s top benchmark." }
    if repeatBest { return "Rebuild consistency in \(skill.lowercased()). Your last attempt was below your best." }
    let focus = role.map { "\($0.rawValue) · " } ?? ""
    return "\(focus)\(skill) \(score.map(String.init) ?? "—") · \(cue(id))"
  }

  private func cue(_ id: DrillID) -> String {
    switch id {
    case .sprint10: "Drive through the first few steps to win short races."
    case .sprint20: "Accelerate through the line to reach space sooner."
    case .juggling: "Keep touches close to settle an awkward ball."
    case .coneSlalom: "Cut tightly without touching a cone to escape pressure."
    case .firstTouch: "Direct the first touch into space on your less consistent side."
    case .longPass: "Aim for the inner circle to sharpen switches of play."
    case .mile: "Hold an even pace to build endurance for longer runs."
    case .wallPassing: "Hit the same spot repeatedly to tighten short passes."
    case .targetShooting: "Pick a corner before each shot to improve placement."
    case .weakFootSlalom: "Keep the ball close when turning onto your weaker side."
    case .weakFootWallPassing: "Find the target without switching to your stronger foot."
    }
  }
}
