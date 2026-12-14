import SwiftUI
import UIKit

struct ScoutReportView: View {
  let store: AeroStore
  @State private var shareFile: ScoutReportPDFFile?
  @State private var exportedURL: URL?
  @State private var exportFailed = false

  var body: some View {
    ScrollView {
      if let profile = store.profile {
        let rating = AeroRating(profile: profile, sessions: store.sessions, asOf: .now)
        ScoutReportContent(
          profile: profile,
          rating: rating,
          history: store.history,
          assessmentDate: rating.records.values.map(\.date).max(),
          exporting: false
        )
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
      } else {
        ContentUnavailableView("No player profile", systemImage: "person.crop.circle", description: Text("Create a profile to build a scout report."))
          .padding(.top, 48)
      }
    }
    .background(AeroTheme.background.ignoresSafeArea())
    .navigationTitle("Scout Report")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button(action: exportReport) {
          Label("Share report", systemImage: "square.and.arrow.up")
        }
        .disabled(store.profile == nil)
      }
    }
    .sheet(item: $shareFile, onDismiss: cleanupExport) { file in
      ScoutReportShareSheet(url: file.url)
        .ignoresSafeArea()
    }
    .alert("Couldn’t create report", isPresented: $exportFailed) {
      Button("OK", role: .cancel) { }
    } message: {
      Text("Try sharing the report again.")
    }
  }

  private func exportReport() {
    guard let profile = store.profile else { return }
    let rating = AeroRating(profile: profile, sessions: store.sessions, asOf: .now)
    let content = ScoutReportContent(
      profile: profile,
      rating: rating,
      history: store.history,
      assessmentDate: rating.records.values.map(\.date).max(),
      exporting: true
    )
    if let url = ScoutReportPDF.render(content) {
      cleanupExport()
      exportedURL = url
      shareFile = ScoutReportPDFFile(url: url)
    } else {
      exportFailed = true
    }
  }

  private func cleanupExport() {
    if let exportedURL {
      try? FileManager.default.removeItem(at: exportedURL)
      self.exportedURL = nil
    }
  }
}

private struct ScoutReportContent: View {
  let profile: PlayerProfile
  let rating: AeroRating
  let history: [PositionRatingSnapshot]
  let assessmentDate: Date?
  let exporting: Bool

  private var measuredScores: [Attribute: Int] { rating.scores }
  private var preferredRole: PositionRole? { profile.position?.role }
  private var dnaMatches: [StyleMatch] { PlayerDNA.matches(for: rating) }
  private var recentHistory: [PositionRatingSnapshot] {
    var days: [PositionRatingSnapshot] = []
    let calendar = Calendar.current
    let now = Date.now
    for snapshot in history where snapshot.date <= now {
      if let last = days.last, calendar.isDate(last.date, inSameDayAs: snapshot.date) { continue }
      days.append(snapshot)
      if days.count == 6 { break }
    }
    return days
  }
  private var records: [(DrillID, AeroRating.Record)] {
    DrillID.allCases.compactMap { id in rating.records[id].map { (id, $0) } }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      brand
      identity
      ratingCard
      attributes
      strengthsAndGaps
      dna
      positionRankings
      completeness
      personalRecords
      ratingHistory
      observations
      privacyAndCaveats
      footer
    }
    .padding(exporting ? 24 : AeroTheme.gutter)
    .frame(maxWidth: exporting ? .infinity : 560, alignment: .leading)
    .foregroundStyle(AeroTheme.text)
    .background(AeroTheme.background)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityIdentifier(exporting ? "scoutReportExport" : "scoutReport")
  }

  private var brand: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text("AERO")
        .font(.system(.headline, design: .rounded, weight: .black))
        .tracking(2.5)
        .foregroundStyle(AeroTheme.actionFill)
      Text("/ SCOUT REPORT")
        .font(.caption.weight(.bold))
        .tracking(1.2)
        .foregroundStyle(AeroTheme.muted)
    }
    .accessibilityElement(children: .combine)
  }

  private var identity: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(profile.name)
        .font(.largeTitle.weight(.bold))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      HStack(spacing: 8) {
        Text(profile.position?.title ?? "Position not set")
        Text("·").accessibilityHidden(true)
        Text(assessmentDate.map { "Assessment \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "No assessment date")
      }
      .font(.subheadline)
      .foregroundStyle(AeroTheme.muted)
      .fixedSize(horizontal: false, vertical: true)
    }
    .aeroCard()
  }

  private var ratingCard: some View {
    HStack(spacing: 20) {
      ZStack {
        Circle().fill(AeroTheme.background)
        AeroRing(progress: rating.selectedRating.map { Double($0) / 99 } ?? Double(rating.records.count) / Double(DrillID.allCases.count), tint: AeroTheme.actionFill, lineWidth: 8)
          .padding(7)
        VStack(spacing: 1) {
          Text(rating.selectedRating.map(String.init) ?? "—")
            .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
            .minimumScaleFactor(0.7)
            .lineLimit(1)
          Text("OVR")
            .font(.caption.weight(.bold))
            .tracking(1)
            .foregroundStyle(AeroTheme.muted)
        }
      }
      .frame(width: 112, height: 112)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Overall rating")
      .accessibilityValue(rating.selectedRating.map(String.init) ?? "Not yet rated")

      VStack(alignment: .leading, spacing: 7) {
        HStack(spacing: 6) {
          Text(rating.records.isEmpty ? "NO RESULTS" : rating.referenceOnly ? "REFERENCE ONLY" : rating.snapshot.isComplete && rating.selectedRating == nil ? "POSITION REQUIRED" : rating.selectedRating == nil ? "IN PROGRESS" : "ESTIMATED OVR")
            .font(.caption2.weight(.bold))
            .tracking(0.8)
            .foregroundStyle(rating.referenceOnly && !rating.records.isEmpty ? AeroTheme.actionFill : AeroTheme.muted)
          if rating.referenceOnly && !rating.records.isEmpty {
            Image(systemName: "info.circle.fill").foregroundStyle(AeroTheme.actionFill).accessibilityHidden(true)
          }
        }
        Text(ratingSummary)
          .font(.headline)
          .fixedSize(horizontal: false, vertical: true)
        Text("0–99 scale · missing drills aren’t scored as zero")
          .font(.footnote)
          .foregroundStyle(AeroTheme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .aeroCard()
    .accessibilityElement(children: .contain)
  }

  private var ratingSummary: String {
    if rating.selectedRating != nil { return preferredRole.map { "\($0.title) estimate" } ?? "Overall estimate" }
    if rating.records.isEmpty { return "No drill results yet" }
    if !rating.snapshot.isComplete { return "Complete all drills for an OVR" }
    return "Choose a position for an OVR"
  }

  private var attributes: some View {
    VStack(alignment: .leading, spacing: 12) {
      reportHeading("Attribute profile", detail: "Six skills · measured drill results")
      AttributeDiagram(scores: measuredScores)
        .frame(maxWidth: 340)
        .accessibilityLabel("Attribute radar chart. Measured values: \(attributeSummary).")
      VStack(spacing: 10) {
        ForEach(Attribute.allCases) { attribute in
          let score = measuredScores[attribute]
          VStack(spacing: 4) {
            HStack {
              Text(attribute.title).font(.subheadline)
              Spacer()
              Text(score.map(String.init) ?? "—")
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(score == nil ? AeroTheme.muted : AeroTheme.text)
            }
            ProgressView(value: Double(score ?? 0), total: 99)
              .tint(score == nil ? AeroTheme.border : AeroTheme.actionFill)
              .accessibilityLabel("\(attribute.title)")
              .accessibilityValue(score.map { "\($0) of 99" } ?? "Not measured")
          }
        }
      }
    }
    .aeroCard()
  }

  private var attributeSummary: String {
    Attribute.allCases.map { attribute in
      "\(attribute.title) \(measuredScores[attribute].map(String.init) ?? "not measured")"
    }.joined(separator: ", ")
  }

  private var strengthsAndGaps: some View {
    VStack(alignment: .leading, spacing: 12) {
      reportHeading("Strengths & gaps", detail: "Compared only across measured attributes")
      if measuredScores.count == 1 {
        Text("Measure a second skill to compare strengths.").font(.subheadline).foregroundStyle(AeroTheme.muted)
      } else if let extremes = ScoutReportAnalysis.extremes(in: measuredScores), extremes.highestScore == extremes.lowestScore {
        Text("All measured attributes are tied at \(extremes.highestScore).")
          .font(.subheadline).foregroundStyle(AeroTheme.muted)
      } else if let extremes = ScoutReportAnalysis.extremes(in: measuredScores) {
        HStack(alignment: .top, spacing: 12) {
          extreme(title: "Strongest", attributes: extremes.highestAttributes, score: extremes.highestScore, symbol: "arrow.up.right")
          extreme(title: "Development focus", attributes: extremes.lowestAttributes, score: extremes.lowestScore, symbol: "scope")
        }
      } else {
        Text("Complete a drill to compare measured attributes.")
          .font(.subheadline).foregroundStyle(AeroTheme.muted)
      }
    }
    .aeroCard()
  }

  private func extreme(title: String, attributes: [Attribute], score: Int, symbol: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(title, systemImage: symbol)
        .font(.caption.weight(.semibold))
        .foregroundStyle(AeroTheme.muted)
      Text(attributes.map(\.title).joined(separator: ", "))
        .font(.subheadline.weight(.semibold))
        .fixedSize(horizontal: false, vertical: true)
      Text("\(score) / 99")
        .font(.caption.monospacedDigit())
        .foregroundStyle(AeroTheme.muted)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(AeroTheme.background, in: .rect(cornerRadius: 12))
    .accessibilityElement(children: .combine)
  }

  private var dna: some View {
    VStack(alignment: .leading, spacing: 10) {
      reportHeading("Player DNA", detail: "Similarity in skill mix, not professional ability")
      let matches = dnaMatches
      if matches.isEmpty {
        Text("More measured results are needed to identify playing styles.")
          .font(.subheadline).foregroundStyle(AeroTheme.muted)
      } else {
        ForEach(Array(matches.prefix(3).enumerated()), id: \.offset) { index, match in
          HStack(spacing: 12) {
            Text(String(format: "%02d", index + 1))
              .font(.caption.monospacedDigit().weight(.bold))
              .foregroundStyle(AeroTheme.actionFill)
            Text(match.style.title)
              .font(.subheadline.weight(.semibold))
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text("\(match.percent)%")
              .font(.subheadline.monospacedDigit().weight(.bold))
              .foregroundStyle(AeroTheme.accent)
          }
          if index < min(matches.count, 3) - 1 { Divider() }
        }
      }
    }
    .aeroCard()
  }

  private var positionRankings: some View {
    VStack(alignment: .leading, spacing: 10) {
      reportHeading("Position rankings", detail: rating.rankings.isEmpty ? "Complete all 11 drills to compare positions" : "Estimated fit · 0–99")
      if rating.rankings.isEmpty {
        Text("Rankings appear after all 11 drills are measured.")
          .font(.subheadline).foregroundStyle(AeroTheme.muted)
      } else {
        ForEach(Array(rating.rankings.enumerated()), id: \.element.id) { index, fit in
          HStack(spacing: 10) {
            Text("\(index + 1)")
              .font(.caption.monospacedDigit().weight(.bold))
              .foregroundStyle(AeroTheme.muted)
              .frame(width: 20, alignment: .leading)
            Text(fit.role.title)
              .font(.subheadline.weight(fit.role == preferredRole ? .bold : .regular))
            if fit.role == preferredRole {
              Text("PREFERRED")
                .font(.system(size: 9, weight: .bold))
                .tracking(0.6)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(AeroTheme.actionFill.opacity(0.18), in: .capsule)
            }
            Spacer()
            Text("\(fit.score.displayed)")
              .font(.subheadline.monospacedDigit().weight(.semibold))
          }
          .accessibilityElement(children: .combine)
          if index < rating.rankings.count - 1 { Divider() }
        }
      }
    }
    .aeroCard()
  }

  private var completeness: some View {
    VStack(alignment: .leading, spacing: 12) {
      reportHeading("Assessment completeness", detail: "Unmeasured skills are left blank")
      completenessRow(title: "Attributes", current: measuredScores.count, total: Attribute.allCases.count)
      completenessRow(title: "Drill records", current: rating.records.count, total: DrillID.allCases.count)
      Text(rating.snapshot.isComplete ? "All attributes measured." : "Partial results show measured scores only.")
        .font(.footnote).foregroundStyle(AeroTheme.muted)
    }
    .aeroCard()
  }

  private func completenessRow(title: String, current: Int, total: Int) -> some View {
    HStack(spacing: 10) {
      Text(title).font(.subheadline)
      Spacer()
      ProgressView(value: Double(current), total: Double(total))
        .tint(AeroTheme.actionFill)
        .frame(maxWidth: 110)
      Text("\(current)/\(total)")
        .font(.caption.monospacedDigit().weight(.semibold))
        .frame(width: 42, alignment: .trailing)
    }
    .accessibilityElement(children: .combine)
  }

  private var personalRecords: some View {
    VStack(alignment: .leading, spacing: 10) {
      reportHeading("Personal records", detail: "Best compatible result for each drill")
      if records.isEmpty {
        Text("No compatible drill records yet.")
          .font(.subheadline).foregroundStyle(AeroTheme.muted)
      } else {
        ForEach(records, id: \.0) { id, record in
          let drill = DashboardCatalog.byID[id]
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
              Text(drill?.title ?? id.rawValue)
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
              if let timing = rating.timingMethod, id == .sprint10 || id == .sprint20 {
                Text("\(timing.title) timing").font(.caption).foregroundStyle(AeroTheme.muted)
              } else {
                Text(drill?.attribute.title ?? "Drill result")
                  .font(.caption).foregroundStyle(AeroTheme.muted)
              }
            }
            Spacer(minLength: 8)
            Text(drill.map { "\($0.formattedResult(record.best)) \($0.unit)" } ?? "—")
              .font(.subheadline.monospacedDigit().weight(.semibold))
              .multilineTextAlignment(.trailing)
          }
          .accessibilityElement(children: .combine)
          if id != records.last?.0 { Divider() }
        }
      }
    }
    .aeroCard()
  }

  private var ratingHistory: some View {
    VStack(alignment: .leading, spacing: 10) {
      let days = recentHistory
      reportHeading("Rating history", detail: days.isEmpty ? "No saved assessment history" : "End of each training day · most recent first")
      if days.isEmpty {
        Text("History appears as you record assessment results.")
          .font(.subheadline).foregroundStyle(AeroTheme.muted)
      } else {
        ForEach(days) { entry in
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
              .font(.subheadline)
            Spacer()
            if let role = preferredRole, let score = entry.positions[role] {
              VStack(alignment: .trailing, spacing: 2) {
                Text("\(role.rawValue) \(score)")
                  .font(.subheadline.monospacedDigit().weight(.semibold))
                Text(entry.timingMethod?.title ?? "Timing not recorded")
                  .font(.caption).foregroundStyle(AeroTheme.muted)
              }
            } else {
              Text("\(entry.coverage)/\(DrillID.allCases.count) drills")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(AeroTheme.muted)
            }
            if entry.referenceOnly {
              Text("REF")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(AeroTheme.actionFill)
            }
          }
          if entry.id != days.last?.id { Divider() }
        }
      }
    }
    .aeroCard()
  }

  private var observations: some View {
    VStack(alignment: .leading, spacing: 10) {
      reportHeading("Scout observations", detail: "What to work on next")
      ForEach(Array(ScoutReportAnalysis.observations(for: rating).enumerated()), id: \.offset) { _, observation in
        Label(observation, systemImage: "checkmark")
          .font(.subheadline)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .aeroCard()
  }

  private var privacyAndCaveats: some View {
    VStack(alignment: .leading, spacing: 7) {
      Label("PRIVATE PLAYER DATA", systemImage: "lock.fill")
        .font(.caption.weight(.bold)).tracking(0.8)
        .foregroundStyle(AeroTheme.muted)
      Text("Estimates reflect standardized drills, not match performance. OVR and position fit are estimates, not predictions.")
        .font(.footnote).fixedSize(horizontal: false, vertical: true)
      if rating.referenceOnly && !rating.records.isEmpty {
        Text("Reference-only: age is outside the 16–17 benchmark cohort, so estimates use reference benchmarks.")
          .font(.footnote).fixedSize(horizontal: false, vertical: true)
      }
    }
    .aeroCard()
  }

  private var footer: some View {
    HStack {
      Text("AERO")
        .font(.caption.weight(.black)).tracking(1.8)
        .foregroundStyle(AeroTheme.actionFill)
      Spacer()
      Text("SCOUT REPORT · \(Date.now.formatted(date: .abbreviated, time: .omitted))")
        .font(.caption2.weight(.medium)).foregroundStyle(AeroTheme.muted)
    }
    .padding(.horizontal, 4)
  }

  private func reportHeading(_ title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      Text(detail)
        .font(.caption).foregroundStyle(AeroTheme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

private struct ScoutReportPDFFile: Identifiable {
  let id = UUID()
  let url: URL
}

@MainActor
private enum ScoutReportPDF {
  static func render<Content: View>(_ content: Content) -> URL? {
    let renderer = ImageRenderer(content: content.frame(width: 612).fixedSize(horizontal: false, vertical: true))
    renderer.proposedSize = ProposedViewSize(width: 612, height: nil)
    renderer.scale = 3
    renderer.isOpaque = true
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Aero-Scout-Report-\(UUID().uuidString).pdf")
    var rendered = false
    renderer.render(rasterizationScale: 3) { size, draw in
      guard size.width > 0, size.height > 0, size.height.isFinite else { return }
      var page = CGRect(origin: .zero, size: size)
      guard let pdf = CGContext(url as CFURL, mediaBox: &page, nil) else { return }
      pdf.beginPDFPage(nil)
      draw(pdf)
      pdf.endPDFPage()
      pdf.closePDF()
      rendered = true
    }
    guard rendered else {
      try? FileManager.default.removeItem(at: url)
      return nil
    }
    return url
  }
}

private struct ScoutReportShareSheet: UIViewControllerRepresentable {
  let url: URL

  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [url], applicationActivities: nil)
  }

  func updateUIViewController(_ controller: UIActivityViewController, context: Context) { }
}
