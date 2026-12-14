import SwiftUI

struct TrainingResultsView: View {
  let profile: PlayerProfile
  let sessions: [DrillSession]
  let completed: [DrillSession]
  let done: () -> Void

  private typealias DrillResult = (drill: DrillDefinition, method: TimingMethod?, best: DrillSession, previous: DrillSession?)

  private func runGroups(baseline: [DrillSession]) -> [DrillResult] {
    completed.compactMap { session in
      guard let drill = DashboardCatalog.byID[session.drillID],
            session.protocolVersion == drill.protocolVersion else { return nil }
      let previous = drill.personalBest(in: baseline, timingMethod: session.timingMethod)
      return (drill, session.timingMethod, session, previous)
    }
  }

  var body: some View {
    let now = Date.now
    let completedIDs = Set(completed.map(\.id))
    let baseline = sessions.filter { !completedIDs.contains($0.id) }
    let results = runGroups(baseline: baseline)
    let brokenRecords = results.count { result in
      guard let previous = result.previous else { return false }
      return result.drill.lowerIsBetter ? result.best.result < previous.result : result.best.result > previous.result
    }
    let before = AeroRating(profile: profile, sessions: baseline, asOf: now)
    let after = AeroRating(profile: profile, sessions: sessions, asOf: now)

    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        VStack(alignment: .leading, spacing: 6) {
          Text("SESSION COMPLETE")
            .font(.caption.bold()).tracking(1.4)
            .foregroundStyle(AeroTheme.accent)
          Text("Your results")
            .font(AeroTheme.display(.largeTitle))
            .foregroundStyle(AeroTheme.text)
        }
        .padding(.top, 12)

        assessmentCard(before: before, after: after)

        VStack(alignment: .leading, spacing: 14) {
          HStack(alignment: .firstTextBaseline) {
            Text("Drill results")
              .font(.headline)
              .foregroundStyle(AeroTheme.text)
            Spacer()
            Text(brokenRecords == 1 ? "1 RECORD BROKEN" : "\(brokenRecords) RECORDS BROKEN")
              .font(.caption.weight(.bold))
              .foregroundStyle(AeroTheme.accent)
              .multilineTextAlignment(.trailing)
          }
          if results.isEmpty {
            Text("No compatible saved results in this session.")
              .font(.subheadline)
              .foregroundStyle(AeroTheme.muted)
          } else {
            ForEach(Array(results.enumerated()), id: \.offset) { index, result in
              if index > 0 { Divider() }
              drillRow(result)
            }
          }
        }
        .aeroCard()
      }
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.bottom, 16)
      .frame(maxWidth: 620)
      .frame(maxWidth: .infinity)
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Button(action: done) {
        Text("Done")
      }
      .buttonStyle(AeroButtonStyle())
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.top, 10)
      .padding(.bottom, 8)
      .background(AeroTheme.background)
    }
  }

  private func assessmentCard(before: AeroRating, after: AeroRating) -> some View {
    let role = after.preferred ?? after.rankings.first?.role
    let timingMethodsMatch = before.timingMethod == after.timingMethod
    let previous = before.scores
    let current = after.scores
    return VStack(alignment: .leading, spacing: 14) {
      if let role, let newOverall = after.rankings.first(where: { $0.role == role })?.score.displayed {
        let old = timingMethodsMatch ? before.rankings.first(where: { $0.role == role })?.score.displayed : nil
        Text("OVERALL RATING")
          .font(.caption.bold()).tracking(1)
          .foregroundStyle(AeroTheme.muted)
        if after.preferred == nil {
          Text("Best-fit role · \(role.title)")
            .font(.subheadline)
            .foregroundStyle(AeroTheme.muted)
        }
        HStack(spacing: 18) {
          ratingValue(old, label: "BEFORE", tint: AeroTheme.muted)
          Image(systemName: "arrow.right")
            .font(.headline.weight(.semibold))
            .foregroundStyle(AeroTheme.muted)
            .accessibilityHidden(true)
          ratingValue(newOverall, label: "AFTER", tint: AeroTheme.actionFill)
          Spacer(minLength: 0)
          if let old {
            let change = newOverall - old
            Text(change == 0 ? "—" : String(format: "%@%d", change > 0 ? "+" : "", change))
              .font(.title3.monospacedDigit().weight(.bold))
              .foregroundStyle(change > 0 ? AeroTheme.actionFill : AeroTheme.text)
              .accessibilityLabel("Overall rating change, \(change)")
          }
        }
      } else {
        let scored = Attribute.allCases.filter { after.snapshot.attributes[$0]?.measured != nil }.count
        let totalDrills = DashboardCatalog.byID.keys.count
        let loggedDrills = after.snapshot.attributes.values.reduce(0) { $0 + $1.scoredDrills }
        HStack(spacing: 14) {
          VStack(alignment: .leading, spacing: 4) {
            Text("ASSESSMENT PROGRESS")
              .font(.caption.bold()).tracking(1)
              .foregroundStyle(AeroTheme.muted)
            Text("\(scored) of \(Attribute.allCases.count) attributes measured")
              .font(.title3.weight(.bold))
              .foregroundStyle(AeroTheme.text)
            Text("\(min(loggedDrills, totalDrills)) of \(totalDrills) drills logged")
              .font(.subheadline)
              .foregroundStyle(AeroTheme.muted)
          }
          Spacer(minLength: 8)
          ZStack {
            AeroRing(progress: Double(scored) / Double(Attribute.allCases.count), tint: AeroTheme.actionFill, lineWidth: 5)
            Text("\(scored)/\(Attribute.allCases.count)")
              .font(.caption.monospacedDigit().weight(.bold))
              .foregroundStyle(AeroTheme.text)
          }
          .frame(width: 54, height: 54)
        }
      }

      if !timingMethodsMatch {
        Text("Overall and speed changes are hidden because sprint timing methods do not match.")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
      }

      Divider()

      Text("ATTRIBUTE CHANGES")
        .font(.caption.bold()).tracking(1)
        .foregroundStyle(AeroTheme.muted)
      ForEach(Attribute.allCases) { attribute in
        let prior = attribute == .speed && !timingMethodsMatch ? nil : previous[attribute]
        HStack(spacing: 10) {
          Circle()
            .fill(attribute.tint)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
          Text(attribute.title)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(AeroTheme.text)
          Spacer(minLength: 4)
          Text(prior.map(String.init) ?? "—")
          Image(systemName: "arrow.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(AeroTheme.muted)
            .accessibilityHidden(true)
          Text(current[attribute].map(String.init) ?? "—")
            .fontWeight(.semibold)
            .foregroundStyle(AeroTheme.text)
        }
        .font(.subheadline.monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(attribute.title)
        .accessibilityValue("Before \(prior.map(String.init) ?? "not rated"), after \(current[attribute].map(String.init) ?? "not rated")")
      }
    }
    .aeroCard()
  }

  private func ratingValue(_ score: Int?, label: String, tint: Color) -> some View {
    VStack(spacing: 5) {
      ZStack {
        AeroRing(progress: Double(score ?? 0) / 99, tint: tint, lineWidth: 5)
        Text(score.map(String.init) ?? "—")
          .font(.title2.monospacedDigit().weight(.bold))
          .foregroundStyle(AeroTheme.text)
          .minimumScaleFactor(0.7)
          .lineLimit(1)
      }
      .frame(width: 58, height: 58)
      Text(label)
        .font(.caption2.weight(.bold))
        .foregroundStyle(AeroTheme.muted)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label == "BEFORE" ? "Before overall rating" : "After overall rating")
    .accessibilityValue(score.map { "\($0) out of 99" } ?? "Not rated")
  }

  private func drillRow(_ group: DrillResult) -> some View {
    let broke = group.previous.map { group.drill.lowerIsBetter ? group.best.result < $0.result : group.best.result > $0.result } ?? false
    let detail: String = if broke {
      "New best · previous \(group.drill.formattedResult(group.previous!.result)) \(group.drill.unit)"
    } else if let previous = group.previous {
      "Best \(group.drill.formattedResult(previous.result)) \(group.drill.unit)"
    } else {
      "First recorded result"
    }
    return HStack(alignment: .center, spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        Text(group.drill.title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(AeroTheme.text)
        Text([group.drill.attribute.title, group.method?.title].compactMap { $0 }.joined(separator: " · "))
          .font(.caption)
          .foregroundStyle(AeroTheme.muted)
      }
      Spacer(minLength: 6)
      VStack(alignment: .trailing, spacing: 3) {
        Text("\(group.drill.formattedResult(group.best.result)) \(group.drill.unit)")
          .font(.subheadline.monospacedDigit().weight(.bold))
          .foregroundStyle(AeroTheme.text)
        Text(detail)
          .font(.caption)
          .foregroundStyle(broke ? AeroTheme.accent : AeroTheme.muted)
          .multilineTextAlignment(.trailing)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(group.drill.title)
    .accessibilityValue("\(group.drill.formattedResult(group.best.result)) \(group.drill.unit). \(detail)")
  }
}
