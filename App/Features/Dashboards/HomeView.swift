import SwiftUI

struct HomeView: View {
  let store: AeroStore
  let profile: PlayerProfile
  let rating: AeroRating
  let date: Date
  let history: [PositionRatingSnapshot]
  let plan: [RecommendedDrill]
  let inProgress: Bool
  let openTraining: () -> Void
  let openDrills: () -> Void
  @Environment(\.calendar) private var calendar

  private var change: Int? {
    guard let score = rating.selectedRating, let role = rating.preferred,
          let cutoff = calendar.date(byAdding: .day, value: -30, to: date),
          let timingMethod = rating.timingMethod,
          let baseline = history.first(where: {
            $0.date <= cutoff && $0.referenceOnly == rating.referenceOnly &&
            $0.version == rating.snapshot.version.model && $0.timingMethod == timingMethod
          }), let old = baseline.positions[role] else { return nil }
    return score - old
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        VStack(spacing: 6) {
          header
          OverallRatingGraph(rating: rating, change: change)
        }
        .padding(.top, 4)
        .background {
          HomePitch().padding(.horizontal, -AeroTheme.gutter).padding(.top, -100).padding(.bottom, -74)
        }
        HomeAttributes(rating: rating)
        if rating.rankings.isEmpty || inProgress { training }
        NavigationLink {
          PlayerDNAView(store: store)
        } label: {
          let match = PlayerDNA.matches(for: rating).first
          HStack(spacing: 14) {
            if let match {
              AeroRing(progress: Double(match.percent) / 100, tint: AeroTheme.actionFill, lineWidth: 4)
                .frame(width: 50, height: 50)
                .overlay { Text("\(match.percent)%").font(.caption.bold()).minimumScaleFactor(0.55).lineLimit(1).padding(6) }
            } else {
              Image(systemName: "person.crop.circle")
                .font(.title)
                .foregroundStyle(AeroTheme.accent)
                .frame(width: 46, height: 46)
                .background(AeroTheme.actionFill.opacity(0.13), in: Circle())
            }
            VStack(alignment: .leading, spacing: 4) {
              Text("Player DNA").font(.headline)
              Text(match.map { "Closest style: \($0.style.title)" } ?? "Discover your style and choose one to train for.")
                .font(.footnote).foregroundStyle(AeroTheme.muted)
              if let style = profile.aspiration {
                Text("Training for: \(style.title)").font(.footnote.weight(.medium))
              }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(AeroTheme.muted)
          }
          .aeroCard()
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        PositionFitView(rating: rating)
        if !rating.rankings.isEmpty && !inProgress { training }
        Button("Choose a Drill", systemImage: "soccerball", action: openDrills)
          .font(.headline)
          .frame(minHeight: 44)
          .tint(AeroTheme.accent)
      }
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.bottom, 20)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
    }
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle("Home")
    .toolbar(.hidden, for: .navigationBar)
  }

  private var training: some View {
    RecommendedTrainingView(plan: plan, inProgress: inProgress, open: openTraining)
  }

  private var header: some View {
    HStack(spacing: 16) {
      Text(verbatim: "Aero")
        .font(.system(.largeTitle, weight: .black).italic())
        .tracking(-1.7)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      VStack(alignment: .trailing, spacing: 2) {
        Text(profile.name).font(.headline)
        let age = profile.age(on: date).map { "Age \($0)" }
        Text([profile.position?.title, age].compactMap { $0 }.joined(separator: " · "))
          .font(.caption.weight(.medium))
          .foregroundStyle(AeroTheme.text.opacity(0.78))
      }
      .multilineTextAlignment(.trailing)
      .accessibilityElement(children: .combine)
    }
    .padding(.vertical, 4)
  }
}

private struct HomeAttributes: View {
  let rating: AeroRating
  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .headline) private var ringSize: CGFloat = 52

  var body: some View {
    let count = typeSize.isAccessibilitySize ? 1 : typeSize >= .xxLarge ? 2 : 3
    let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: count)
    VStack(spacing: 14) {
      HStack(alignment: .firstTextBaseline) {
        Text("Attributes").font(.headline).accessibilityAddTraits(.isHeader)
        Spacer()
        NavigationLink {
          SkillProfile(rating: rating)
        } label: {
          HStack(spacing: 4) {
            Text("Breakdown")
            Image(systemName: "chevron.right").font(.caption2.bold()).accessibilityHidden(true)
          }
          .font(.subheadline.weight(.medium))
          .foregroundStyle(AeroTheme.accent)
          .padding(.vertical, 12).contentShape(.rect).padding(.vertical, -12)
        }
      }
      LazyVGrid(columns: columns, spacing: 14) {
        ForEach(Attribute.allCases) { skill in
          let measurement = rating.snapshot.attributes[skill]
          let score = measurement?.measured?.displayed
          let size = min(80, ringSize)
          NavigationLink {
            SkillProfile(rating: rating, focus: skill)
          } label: {
            VStack(spacing: 5) {
              AeroRing(progress: Double(score ?? 0) / 99, tint: skill.tint, lineWidth: 5)
                .frame(width: size, height: size)
                .overlay {
                  if let score {
                    Text(score, format: .number).font(.system(.headline, design: .rounded, weight: .bold)).monospacedDigit()
                      .lineLimit(1).minimumScaleFactor(0.65).padding(6)
                  } else {
                    Image(systemName: skill.symbol).font(.title3.weight(.semibold)).foregroundStyle(skill.tint)
                  }
                }
              Text(skill.title).font(.caption.weight(.semibold))
              if !rating.snapshot.isComplete, let measurement {
                Text("\(measurement.scoredDrills)/\(measurement.totalDrills) tested")
                  .font(.caption2.monospacedDigit()).foregroundStyle(AeroTheme.muted)
              }
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(skill.title)
          .accessibilityValue(score.map { Text("\($0) out of 99") } ?? Text("Not measured"))
        }
      }
    }
    .aeroCard()
  }
}

private extension Attribute {
  var symbol: String {
    switch self {
    case .passing: "arrow.triangle.2.circlepath"
    case .shooting: "scope"
    case .ballControl: "soccerball"
    case .speed: "bolt.fill"
    case .weakFoot: "shoeprints.fill"
    case .physical: "heart.fill"
    }
  }
}

private struct SkillProfile: View {
  let rating: AeroRating
  var focus: Attribute?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if focus == nil, !rating.records.isEmpty { AttributeDiagram(scores: rating.scores).aeroCard() }
        ForEach(focus.map { [$0] } ?? Attribute.allCases) { skill in
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Image(systemName: skill.symbol).foregroundStyle(skill.tint).accessibilityHidden(true)
              Text(skill.title).font(.headline)
              Spacer()
              Text(rating.snapshot.attributes[skill]?.measured?.displayed.formatted() ?? "—")
                .font(.title2.bold().monospacedDigit())
            }
            .accessibilityElement(children: .combine)
            ForEach(DashboardCatalog.byAttribute[skill, default: []]) { drill in
              Divider()
              NavigationLink(value: drill.id) {
                HStack {
                  Text(drill.title)
                  Spacer()
                  if let record = rating.records[drill.id] {
                    Text("\(drill.formattedResult(record.best)) \(drill.unit)").monospacedDigit()
                  } else { Text("Assess").foregroundStyle(AeroTheme.accent) }
                  Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
                }
                .font(.subheadline)
                .frame(minHeight: 44).contentShape(.rect)
              }
              .buttonStyle(.plain)
            }
          }
          .aeroCard()
        }
        Text("Each score averages your measured drill bests on a 0–99 scale. Missing tests don’t count as zero.")
          .font(.footnote).foregroundStyle(AeroTheme.muted)
      }
      .padding(AeroTheme.gutter).frame(maxWidth: 560).frame(maxWidth: .infinity)
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .foregroundStyle(AeroTheme.text)
    .navigationTitle(focus?.title ?? "Attributes")
    .navigationBarTitleDisplayMode(.inline)
  }
}

enum DashboardCatalog {
  static let byID = Dictionary(uniqueKeysWithValues: DrillDefinition.catalog.map { ($0.id, $0) })
  static let byAttribute = Dictionary(grouping: DrillDefinition.catalog, by: \.attribute)
}

struct DashboardDaySchedule: TimelineSchedule {
  let calendar: Calendar

  func entries(from startDate: Date, mode: Mode) -> some Sequence<Date> {
    sequence(first: startDate) {
      calendar.dateInterval(of: .day, for: $0)?.end
    }
  }
}
