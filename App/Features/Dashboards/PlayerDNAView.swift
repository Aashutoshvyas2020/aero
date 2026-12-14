import SwiftUI

struct PlayerDNAView: View {
  let store: AeroStore

  @State private var category: DNAFilter = .all
  @State private var errorMessage: String?
  @Environment(\.dynamicTypeSize) private var typeSize

  private var selected: PlayerArchetype? { store.profile?.aspiration }

  var body: some View {
    let assessment = DNAReadout(profile: store.profile, sessions: store.sessions)
    return ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        introduction
        matchCard(assessment)
        if !assessment.matches.isEmpty {
          closestMatches(assessment)
          styleInsights(assessment)
        }
        if assessment.recordCount > 0 { skillProfile(assessment) }
        aspirationCard(assessment)
        styleLibrary
        methodology
      }
      .padding(.horizontal, AeroTheme.gutter)
      .padding(.top, 12)
      .padding(.bottom, 28)
      .frame(maxWidth: 600)
      .frame(maxWidth: .infinity)
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .foregroundStyle(AeroTheme.text)
    .navigationTitle("Player DNA")
    .navigationBarTitleDisplayMode(.inline)
    .alert("Couldn’t save your style preference", isPresented: Binding(
      get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: {
      Text(errorMessage ?? "Try again.")
    }
  }

  private var introduction: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("DISCOVER YOUR STYLE")
        .font(.caption.weight(.bold))
        .tracking(1.2)
        .foregroundStyle(AeroTheme.muted)
      Text("What makes your game yours?")
        .font(AeroTheme.display(.largeTitle))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      Text("Your playing style starts with the skills you build. Explore the mix behind your game, then choose a style to train toward.")
        .font(.subheadline)
        .foregroundStyle(AeroTheme.muted)
        .fixedSize(horizontal: false, vertical: true)
      PlayerDNAArtwork()
        .frame(height: 164)
        .accessibilityElement()
        .accessibilityLabel("Illustration of six connected football skills on a pitch")
    }
    .aeroCard()
  }

  private func matchCard(_ assessment: DNAReadout) -> some View {
    let closest = assessment.matches.first
    let progress = closest.map { Double($0.percent) / 100 }
      ?? Double(assessment.recordCount) / Double(DrillID.allCases.count)
    let layout = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
      : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
    return VStack(alignment: .leading, spacing: 14) {
      eyebrow("YOUR STYLE MATCH")
      layout {
        ZStack {
          Circle().stroke(AeroTheme.border, lineWidth: 8)
          Circle()
            .trim(from: 0, to: min(1, progress))
            .stroke(AeroTheme.actionFill, style: StrokeStyle(lineWidth: 8, lineCap: .round))
            .rotationEffect(.degrees(-90))
          VStack(spacing: 1) {
            Text(closest.map { "\($0.percent)%" } ?? "\(assessment.recordCount)/\(DrillID.allCases.count)")
              .font(.title3.bold().monospacedDigit())
              .minimumScaleFactor(0.75)
              .lineLimit(1)
            Text(closest == nil ? "drills" : "overlap")
              .font(.caption2.weight(.medium))
              .foregroundStyle(AeroTheme.muted)
          }
        }
        .frame(width: 96, height: 96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(closest.map { "Skill-mix overlap, \($0.percent) percent" }
                            ?? "\(assessment.recordCount) of \(DrillID.allCases.count) drills recorded")
        VStack(alignment: .leading, spacing: 5) {
          Text(closest?.style.title ?? (assessment.isComplete ? "No style match yet" : "Build your skill profile"))
            .font(.title3.weight(.bold))
            .fixedSize(horizontal: false, vertical: true)
          Text(closest?.style.description ?? "Complete all 11 drills to compare your playing style.")
            .font(.footnote)
            .foregroundStyle(AeroTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Text(closest == nil ? "Aero needs a measurable result across all six skills." : "The percentage compares your mix of skills, not your ability against a professional.")
        .font(.footnote.weight(.medium))
        .fixedSize(horizontal: false, vertical: true)
    }
    .aeroCard()
  }

  private func closestMatches(_ assessment: DNAReadout) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      eyebrow("CLOSEST STYLES")
      ForEach(assessment.matches.prefix(3)) { match in
        HStack(spacing: 10) {
          Text(match.style.title).font(.subheadline.weight(.semibold))
          Spacer(minLength: 8)
          Text("\(match.percent)%")
            .font(.subheadline.bold().monospacedDigit())
            .foregroundStyle(AeroTheme.accent)
            .accessibilityLabel("\(match.percent) percent skill-mix overlap")
        }
        .frame(minHeight: 32)
        if match.id != assessment.matches.prefix(3).last?.id { Divider() }
      }
    }
    .aeroCard()
  }

  private func skillProfile(_ assessment: DNAReadout) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline) {
        eyebrow("SIX SKILLS")
        Spacer()
        Text("\(assessment.recordCount) of \(DrillID.allCases.count) drills")
          .font(.caption.weight(.medium))
          .foregroundStyle(AeroTheme.muted)
      }
      ForEach(Attribute.allCases) { attribute in
        let measured = assessment.rating?.snapshot.attributes[attribute]?.measured
        HStack(spacing: 10) {
          Text(attribute.title)
            .font(.subheadline.weight(.medium))
          Spacer(minLength: 4)
          if assessment.isComplete, let measured {
            ProgressView(value: min(99, max(0, measured.raw)), total: 99)
              .tint(AeroTheme.accent)
              .frame(maxWidth: 90)
              .accessibilityLabel("\(attribute.title) rating")
            Text(measured.displayed.formatted())
              .font(.caption.bold().monospacedDigit())
              .frame(minWidth: 24, alignment: .trailing)
          } else {
            Text(measured == nil ? "Not measured" : "In progress")
              .font(.caption.weight(.medium))
              .foregroundStyle(AeroTheme.muted)
          }
        }
        .frame(minHeight: 32)
      }
    }
    .aeroCard()
  }

  private func styleInsights(_ assessment: DNAReadout) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      eyebrow("STRENGTHS & GAPS")
      if let style = assessment.featured {
        Text("\(style.title) emphasizes \(style.focusAttributes.map(\.title).formatted(.list(type: .and))).")
          .font(.subheadline).foregroundStyle(AeroTheme.muted)
      }
      if assessment.isComplete, let rating = assessment.rating, let featured = assessment.featured,
         let strongest = strongestSkill(for: featured, in: rating),
         let growth = growthSkill(for: featured, in: rating),
         let strongestScore = rating.snapshot.attributes[strongest]?.measured?.raw,
         let growthScore = rating.snapshot.attributes[growth]?.measured?.raw,
         strongestScore > growthScore {
        insightRow(title: "Strength", attribute: strongest)
        Divider()
        insightRow(title: "Growth focus", attribute: growth)
      } else {
        Text("Your scores are level across this style’s three key skills.")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .aeroCard()
  }

  private func insightRow(title: String, attribute: Attribute) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Text(title == "Strength" ? "+" : "−")
        .font(.subheadline.weight(.bold))
        .foregroundStyle(AeroTheme.accent)
        .frame(width: 22)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(AeroTheme.muted)
        Text(attribute.title).font(.subheadline.weight(.semibold))
      }
    }
  }

  private func strongestSkill(for style: PlayerArchetype, in rating: AeroRating) -> Attribute? {
    style.focusAttributes.max { lhs, rhs in
      rating.snapshot.attributes[lhs]!.measured!.raw < rating.snapshot.attributes[rhs]!.measured!.raw
    }
  }

  private func growthSkill(for style: PlayerArchetype, in rating: AeroRating) -> Attribute? {
    style.focusAttributes.min { lhs, rhs in
      rating.snapshot.attributes[lhs]!.measured!.raw < rating.snapshot.attributes[rhs]!.measured!.raw
    }
  }

  private func aspirationCard(_ assessment: DNAReadout) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      eyebrow("CHOOSE AN ASPIRATION")
      if let featured = assessment.featured {
        Text(assessment.selected == nil ? "A style to grow into" : "Training toward \(featured.title)")
          .font(.title3.weight(.bold))
        Text(featured.description)
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
          .fixedSize(horizontal: false, vertical: true)
        if assessment.selected == nil {
          Button("Train toward \(featured.title)") { saveAspiration(featured) }
            .buttonStyle(AeroButtonStyle())
        } else {
          Button("Clear aspiration") { saveAspiration(nil) }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
        }
      } else {
        Text("Pick a direction, not a label.")
          .font(.title3.weight(.bold))
        Text("Choose any style below as a training preference. It will guide recommendations even before your profile is complete.")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .aeroCard()
  }

  private var styleLibrary: some View {
    VStack(alignment: .leading, spacing: 12) {
      eyebrow("STYLE LIBRARY")
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(DNAFilter.allCases) { filter in
            Button(filter.title) { category = filter }
              .font(.caption.weight(.semibold))
              .foregroundStyle(category == filter ? AeroTheme.ink : AeroTheme.text)
              .padding(.horizontal, 14)
              .frame(minHeight: 44)
              .background(category == filter ? AeroTheme.actionFill : AeroTheme.elevated,
                          in: Capsule())
              .accessibilityAddTraits(category == filter ? .isSelected : [])
          }
        }
      }
      .scrollIndicators(.hidden)
      ForEach(visibleStyles) { style in
        Button {
          saveAspiration(selected == style ? nil : style)
        } label: {
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(style.title).font(.headline)
                Text(style.category.title.uppercased())
                  .font(.caption2.weight(.bold))
                  .tracking(0.8)
                  .foregroundStyle(AeroTheme.muted)
              }
              Spacer(minLength: 8)
              if selected == style {
                Label("Selected", systemImage: "checkmark.circle.fill")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(AeroTheme.accent)
              } else {
                Image(systemName: "plus.circle")
                  .font(.title3)
                  .foregroundStyle(AeroTheme.accent)
                  .accessibilityHidden(true)
              }
            }
            Text(style.description)
              .font(.subheadline)
              .foregroundStyle(AeroTheme.muted)
              .fixedSize(horizontal: false, vertical: true)
          }
          .padding(14)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(AeroTheme.surface, in: .rect(cornerRadius: AeroTheme.controlRadius))
          .contentShape(.rect(cornerRadius: AeroTheme.controlRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(style.title), \(style.description)\(selected == style ? ", selected, tap to clear" : ", tap to choose")")
      }
    }
    .aeroCard()
  }

  private var visibleStyles: [PlayerArchetype] {
    guard let selectedCategory = category.archetypeCategory else { return PlayerArchetype.allCases }
    return PlayerArchetype.allCases.filter { $0.category == selectedCategory }
  }

  private var methodology: some View {
    Text("Aero style profiles compare the balance of six measured training skills. They are not professional-player comparisons, match ratings, or scouting assessments.")
      .font(.footnote)
      .foregroundStyle(AeroTheme.muted)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 4)
  }

  private func eyebrow(_ title: String) -> some View {
    Text(title)
      .font(.caption.weight(.bold))
      .tracking(1)
      .foregroundStyle(AeroTheme.muted)
      .accessibilityAddTraits(.isHeader)
  }

  private func saveAspiration(_ style: PlayerArchetype?) {
    guard var profile = store.profile else { return }
    profile.aspiration = style
    do {
      try store.saveProfile(profile)
      errorMessage = nil
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

private struct DNAReadout {
  let rating: AeroRating?
  let matches: [StyleMatch]
  let selected: PlayerArchetype?
  let recordCount: Int
  let isComplete: Bool

  var featured: PlayerArchetype? { selected ?? matches.first?.style }

  init(profile: PlayerProfile?, sessions: [DrillSession]) {
    guard let profile else {
      rating = nil
      matches = []
      selected = nil
      recordCount = 0
      isComplete = false
      return
    }
    let rating = AeroRating(profile: profile, sessions: sessions, asOf: .now)
    self.rating = rating
    matches = PlayerDNA.matches(for: rating)
    selected = profile.aspiration
    recordCount = rating.records.count
    isComplete = rating.snapshot.isComplete
  }
}

private enum DNAFilter: String, CaseIterable, Identifiable {
  case all, attack, midfield, widePlay

  var id: Self { self }
  var title: String {
    switch self {
    case .all: "All styles"
    case .attack: ArchetypeCategory.attack.title
    case .midfield: ArchetypeCategory.midfield.title
    case .widePlay: ArchetypeCategory.widePlay.title
    }
  }
  var archetypeCategory: ArchetypeCategory? {
    switch self {
    case .all: nil
    case .attack: .attack
    case .midfield: .midfield
    case .widePlay: .widePlay
    }
  }
}

private struct PlayerDNAArtwork: View {
  private let locations: [CGPoint] = [
    CGPoint(x: 0.13, y: 0.32), CGPoint(x: 0.29, y: 0.72), CGPoint(x: 0.48, y: 0.25),
    CGPoint(x: 0.52, y: 0.73), CGPoint(x: 0.72, y: 0.33), CGPoint(x: 0.88, y: 0.69),
  ]

  var body: some View {
    GeometryReader { geometry in
      ZStack {
        Canvas { context, size in
          let field = CGRect(x: 1, y: 1, width: size.width - 2, height: size.height - 2)
          let outline = Path(roundedRect: field, cornerRadius: 18)
          context.fill(outline, with: .color(AeroTheme.accent.opacity(0.08)))
          context.stroke(outline, with: .color(AeroTheme.accent.opacity(0.38)), lineWidth: 1.5)

          var markings = Path()
          markings.move(to: CGPoint(x: size.width / 2, y: 2))
          markings.addLine(to: CGPoint(x: size.width / 2, y: size.height - 2))
          markings.addEllipse(in: CGRect(x: size.width / 2 - 27, y: size.height / 2 - 27, width: 54, height: 54))
          markings.addEllipse(in: CGRect(x: size.width / 2 - 3, y: size.height / 2 - 3, width: 6, height: 6))
          context.stroke(markings, with: .color(AeroTheme.accent.opacity(0.28)), lineWidth: 1)

          var route = Path()
          for (index, location) in locations.enumerated() {
            let point = CGPoint(x: size.width * location.x, y: size.height * location.y)
            if index == 0 { route.move(to: point) } else { route.addLine(to: point) }
          }
          context.stroke(route, with: .color(AeroTheme.actionFill.opacity(0.32)),
                         style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 5]))
        }
        ForEach(Array(Attribute.allCases.enumerated()), id: \.element) { index, attribute in
          Text(attribute.code)
            .font(.caption2.weight(.bold).monospaced())
            .foregroundStyle(AeroTheme.text)
            .frame(width: 42, height: 32)
            .background(AeroTheme.surface, in: Capsule())
            .overlay(Capsule().stroke(AeroTheme.border, lineWidth: 1))
            .position(x: geometry.size.width * locations[index].x,
                      y: geometry.size.height * locations[index].y)
        }
        Text("PLAY")
          .font(.caption2.weight(.heavy))
          .tracking(1)
          .foregroundStyle(AeroTheme.ink)
          .padding(.horizontal, 8)
          .padding(.vertical, 5)
          .background(AeroTheme.actionFill, in: Capsule())
          .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
      }
    }
    .accessibilityHidden(true)
  }
}
