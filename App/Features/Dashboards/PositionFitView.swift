import SwiftUI

struct PositionFitView: View {
  let rating: AeroRating

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text("Position Fit")
          .font(AeroTheme.display(.title3))
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        Text(rating.rankings.isEmpty ? "Provisional" : "Estimated OVR")
          .font(.caption.weight(.medium))
          .foregroundStyle(AeroTheme.muted)
      }
      if let first = rating.rankings.first {
        let impacts = rating.impacts(for: first.role)
        let leaders = impacts.sorted { ($0.contribution ?? 0) > ($1.contribution ?? 0) }
        if let strength = leaders.first, let opportunity = impacts.max(by: { ($0.opportunity ?? 0) < ($1.opportunity ?? 0) }) {
          Text(insight(role: first.role, strength: strength, opportunity: opportunity))
            .font(.subheadline)
            .foregroundStyle(AeroTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(rating.rankings.prefix(3)) { fit in
          roleLink(fit.role, score: fit.score.displayed, leading: abs(fit.score.raw - first.score.raw) < 1e-9)
        }
        DisclosureGroup("All positions") {
          ForEach(rating.rankings.dropFirst(3)) { fit in
            roleLink(fit.role, score: fit.score.displayed, leading: abs(fit.score.raw - first.score.raw) < 1e-9)
          }
        }
        Text("Based on six training attributes, not defending or match performance.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      } else {
        Text("Complete each drill to compare 10 outfield roles. Untested drills don’t lower your scores.")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
        let missing = DrillDefinition.catalog.filter { rating.records[$0.id] == nil }
        DisclosureGroup("Assessments left (\(missing.count))") {
          ForEach(missing) { drill in
            NavigationLink(value: drill.id) {
              HStack {
                Text(drill.title)
                Spacer()
                Image(systemName: "arrow.forward").accessibilityHidden(true)
              }
              .font(.subheadline)
              .frame(minHeight: 44)
              .contentShape(.rect)
            }
            .buttonStyle(.plain)
          }
        }
        Divider()
        DisclosureGroup("Explore positions") {
          ForEach(PositionRole.allCases) { role in roleLink(role) }
        }
      }
      if let method = rating.timingMethod, rating.records[.sprint10] == nil || rating.records[.sprint20] == nil {
        Text("Use \(method.title.lowercased()) times for both sprint distances.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }
      Text(rating.referenceOnly
        ? "Ages 16–17 reference only. Scores aren’t adjusted for your age."
        : "Only results recorded at ages 16–17 count toward these scores.")
        .font(.footnote)
        .foregroundStyle(AeroTheme.muted)
    }
    .font(.subheadline.weight(.semibold))
    .tint(AeroTheme.accent)
    .aeroCard()
  }

  private func insight(role: PositionRole, strength: AttributeImpact, opportunity: AttributeImpact) -> String {
    let lead = "\(strength.attribute.title) contributes most to your \(role.title.lowercased()) rating."
    guard let room = opportunity.opportunity, room > 0 else { return lead }
    return lead + " \(opportunity.attribute.title) has the most room to lift it."
  }

  private func roleLink(_ role: PositionRole, score: Int? = nil, leading: Bool = false) -> some View {
    NavigationLink(value: role) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          Text(role.title).font(.headline)
          HStack(spacing: 6) {
            Text(role.rawValue)
            if leading { Text("Best fit") }
            if rating.preferred == role { Text("Preferred") }
          }
          .font(.caption.weight(.medium))
          .foregroundStyle(leading ? AeroTheme.text : AeroTheme.muted)
        }
        Spacer(minLength: 0)
        if let score {
          Text(score, format: .number)
            .font(.title3.bold().monospacedDigit())
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(leading ? AeroTheme.ink : AeroTheme.text)
            .background(leading ? AeroTheme.actionFill : AeroTheme.elevated, in: .capsule)
        }
        Image(systemName: "arrow.forward")
          .font(.caption.bold())
          .foregroundStyle(AeroTheme.muted)
          .accessibilityHidden(true)
      }
      .frame(minHeight: 50)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
  }
}
