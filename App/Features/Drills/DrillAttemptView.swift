import SwiftUI

struct DrillAttemptView: View {
  let drill: DrillDefinition
  let store: AeroStore
  let id: UUID
  let locale: Locale
  private let combineID: UUID?
  private let isEditing: Bool
  private let fixedTimingMethod: TimingMethod?
  private let originalVisionVersion: Int?
  private let onSave: (DrillSession) -> Void
  private let numberFields: [AttemptNumberField]

  @State private var original: AttemptDraft
  @State private var draft: AttemptDraft
  @State private var isSaving = false
  @State private var confirmsDiscard = false
  @State private var saveError: String?
  @State private var showsSaveError = false
  @FocusState private var focus: AttemptFocus?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.calendar) private var calendar
  @Environment(\.dynamicTypeSize) private var typeSize

  init(
    drill: DrillDefinition,
    store: AeroStore,
    id: UUID,
    session: DrillSession?,
    locale: Locale,
    trialTimes: [Double] = [],
    timingMethod: TimingMethod? = nil,
    combineID: UUID? = nil,
    onSave: @escaping (DrillSession) -> Void = { _ in }
  ) {
    self.drill = drill
    self.store = store
    self.id = id
    self.locale = locale
    self.combineID = session?.combineID ?? combineID
    isEditing = session != nil
    fixedTimingMethod = session?.timingMethod == .video ? .video : session?.combineID == nil ? timingMethod : session?.timingMethod
    originalVisionVersion = session?.visionVersion
    self.onSave = onSave
    let fields = AttemptNumberField.fields(for: drill.id)
    numberFields = fields
    let draft = AttemptDraft(
      drill: drill.id,
      session: session,
      fieldCount: fields.count,
      locale: locale,
      trialTimes: trialTimes,
      timingMethod: timingMethod
    )
    _original = State(initialValue: draft)
    _draft = State(initialValue: draft)
  }

  var body: some View {
    let numbers = zip(numberFields, draft.numbers).map { field, text in
      field.parse(text, locale: locale)
    }
    let preview = preview(with: numbers)
    let session = try? preview?.get()
    let hasInvalidInput = numbers.indices.contains { numbers[$0] == nil && !draft.numbers[$0].isEmpty }
    let validationError: String? = if case .failure(let error)? = preview { error.localizedDescription } else { nil }
    let result = AttemptResult(
      drill: drill,
      session: session,
      needsCorrection: hasInvalidInput || validationError != nil,
      saveFailed: saveError != nil
    )
    let hasChanges = draft != original

    NavigationStack {
      Form {
        if typeSize.isAccessibilitySize {
          Section { result }
            .listRowBackground(AeroTheme.surface)
        }

        if let originalVisionVersion {
          Section {
            Label("Reviewed in Aero Vision v\(originalVisionVersion)", systemImage: "camera")
              .font(.subheadline)
            Text("Changing the result removes the video review label.")
              .font(.footnote)
              .foregroundStyle(AeroTheme.muted)
          }
          .listRowBackground(AeroTheme.surface)
        }

        AttemptInputs(
          drill: drill,
          fields: numberFields,
          numbers: numbers,
          validationError: validationError,
          locale: locale,
          fixedTimingMethod: fixedTimingMethod,
          draft: $draft,
          focus: $focus
        )

        Section("Details") {
          DatePicker("Date", selection: Binding(
            get: { draft.performedAt },
            set: { date in
              draft.performedAt = calendar.isDate(date, inSameDayAs: original.performedAt)
                ? original.performedAt : date
            }
          ), in: ...Date.now, displayedComponents: .date)
          .disabled(combineID != nil)
          TextField("Notes (optional)", text: $draft.notes, axis: .vertical)
            .lineLimit(3...6)
            .focused($focus, equals: .notes)
        }
        .listRowBackground(AeroTheme.surface)
      }
      .scrollContentBackground(.hidden)
      .background(AeroTheme.background.ignoresSafeArea())
      .safeAreaInset(edge: .top, spacing: 0) {
        if !typeSize.isAccessibilitySize {
          result
            .padding(.horizontal, AeroTheme.gutter)
            .padding(.vertical, 10)
            .background(AeroTheme.background)
            .overlay(alignment: .bottom) { Divider() }
        }
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(isEditing ? "Edit Attempt" : "Log Attempt")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", action: requestDismiss)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            if let session { save(session) }
          }
          .disabled(session == nil || isSaving)
        }
        ToolbarItemGroup(placement: .keyboard) {
          if case .number(let index) = focus, index + 1 < numberFields.count {
            Button("Next") { focus = .number(index + 1) }
          }
          Spacer()
          Button("Done") { focus = nil }
        }
      }
      .alert("Discard Changes?", isPresented: $confirmsDiscard) {
        Button("Discard Changes", role: .destructive) { dismiss() }
        Button("Keep Editing", role: .cancel) {}
      } message: {
        Text("Changes to this attempt have not been saved.")
      }
      .alert("Couldn’t Save Attempt", isPresented: $showsSaveError, presenting: saveError) { _ in
        Button("OK", role: .cancel) {}
      } message: { error in
        Text("\(error)\n\nYour entries are still here. Try saving again.")
      }
    }
    .interactiveDismissDisabled(hasChanges)
    .presentationDragIndicator(.visible)
    .sensoryFeedback(.error, trigger: showsSaveError) { _, showing in showing }
  }

  private func requestDismiss() {
    if draft == original {
      dismiss()
    } else {
      focus = nil
      confirmsDiscard = true
    }
  }

  private func preview(with numbers: [AttemptNumber?]) -> Result<DrillSession, Error>? {
    guard let input = draft.input(for: drill.id, numbers: numbers) else { return nil }
    return Result {
      try DrillSession(id: id, drill: drill, performedAt: draft.performedAt, input: input,
                       notes: draft.notes, combineID: combineID,
                       visionVersion: draft.numbers == original.numbers && draft.passPoints == original.passPoints ? originalVisionVersion : nil)
    }
  }

  private func save(_ session: DrillSession) {
    guard !isSaving else { return }
    isSaving = true
    do {
      try store.saveSession(session)
      onSave(session)
      dismiss()
    } catch {
      isSaving = false
      saveError = error.localizedDescription
      showsSaveError = true
    }
  }
}

private enum AttemptFocus: Hashable {
  case number(Int)
  case notes
}

private struct AttemptInputs: View {
  let drill: DrillDefinition
  let fields: [AttemptNumberField]
  let numbers: [AttemptNumber?]
  let validationError: String?
  let locale: Locale
  let fixedTimingMethod: TimingMethod?
  @Binding var draft: AttemptDraft
  let focus: FocusState<AttemptFocus?>.Binding

  var body: some View {
    Section {
      if (drill.id == .sprint10 || drill.id == .sprint20), fixedTimingMethod == nil {
        Picker("Timing method", selection: $draft.method) {
          Text("Select method").tag(nil as TimingMethod?)
          ForEach(TimingMethod.allCases.filter { $0 != .video }) { method in
            Text(method.title).tag(method as TimingMethod?)
          }
        }
        .pickerStyle(.menu)
      }

      if drill.id == .longPass {
        ForEach(0..<10, id: \.self) { index in
          Picker("Pass \(index + 1) score", selection: $draft.passPoints[index]) {
            Text("Select points").tag(nil as Int?)
            Text("8 points").tag(8 as Int?)
            Text("4 points").tag(4 as Int?)
            Text("2 points").tag(2 as Int?)
            Text("0 points (miss)").tag(0 as Int?)
          }
          .pickerStyle(.menu)
        }
      }

      ForEach(fields.indices, id: \.self) { index in
        let field = fields[index]
        VStack(alignment: .leading, spacing: 8) {
          Text(field.title)
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)

          HStack(spacing: 10) {
            if !field.isDecimal {
              countButton(index, field: field, direction: -1, title: "Decrease \(Text(field.title))")
            }

            TextField(field.title, text: $draft.numbers[index], prompt: Text("0").foregroundStyle(AeroTheme.muted))
              .font(.system(.largeTitle, design: .rounded).weight(.semibold))
              .monospacedDigit()
              .multilineTextAlignment(.center)
              .keyboardType(field.isDecimal ? .decimalPad : .numberPad)
              .submitLabel(index + 1 < fields.count ? .next : .done)
              .focused(focus, equals: .number(index))
              .onSubmit {
                focus.wrappedValue = index + 1 < fields.count ? .number(index + 1) : nil
              }
              .accessibilityLabel(field.title)
              .accessibilityHint(field.guidance)
              .frame(minHeight: 58)
              .frame(maxWidth: .infinity)

            Text(field.unit)
              .font(.subheadline.weight(.medium))
              .foregroundStyle(AeroTheme.muted)
              .fixedSize()

            if !field.isDecimal {
              countButton(index, field: field, direction: 1, title: "Increase \(Text(field.title))")
            }
          }

          if !draft.numbers[index].isEmpty, numbers[index] == nil {
            Label(field.guidance, systemImage: "exclamationmark.circle")
              .font(.caption)
              .foregroundStyle(AeroTheme.text)
          }
        }
        .padding(.vertical, 4)
      }
    } header: {
      Text(drill.title)
        .font(.headline)
        .foregroundStyle(AeroTheme.text)
        .textCase(nil)
    } footer: {
      if let validationError {
        Label(validationError, systemImage: "exclamationmark.circle")
          .font(.footnote)
          .foregroundStyle(AeroTheme.text)
      }
    }
    .listRowBackground(AeroTheme.surface)
  }

  private func countButton(_ index: Int, field: AttemptNumberField, direction: Int, title: LocalizedStringKey) -> some View {
    let count = numbers[index]?.count ?? 0
    let limit = field.maximumCount ?? Int.max
    let disabled = direction < 0 ? count == 0 : count >= limit
    return Button {
      let next = direction < 0 ? count - 1 : count + 1
      draft.numbers[index] = next.formatted(.number.locale(locale).grouping(.never))
      focus.wrappedValue = nil
    } label: {
      Image(systemName: direction < 0 ? "minus" : "plus")
        .font(.headline.weight(.semibold))
        .foregroundStyle(AeroTheme.text)
        .frame(width: 44, height: 44)
        .background(AeroTheme.background, in: Circle())
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .accessibilityLabel(title)
    .accessibilityValue(count.formatted(.number.locale(locale)))
  }
}

private struct AttemptResult: View {
  let drill: DrillDefinition
  let session: DrillSession?
  let needsCorrection: Bool
  let saveFailed: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(saveFailed ? "Save failed · try again" : "Result preview")
        .font(.footnote)
        .foregroundStyle(AeroTheme.muted)
      if let session {
        let unit = drill.unit == "s" ? Text("seconds") : Text(drill.unit)
        let value = Text(drill.formattedResult(session.result))
          .font(.headline.monospacedDigit())
        Text("\(value) \(unit)")
          .foregroundStyle(AeroTheme.accent)
      } else {
        Text(needsCorrection ? "Check measurements" : "Complete measurements")
          .font(.subheadline)
          .foregroundStyle(AeroTheme.muted)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

private struct AttemptDraft: Equatable {
  var performedAt: Date
  var notes: String
  var method: TimingMethod?
  var numbers: [String] = []
  var passPoints: [Int?] = []

  init(drill: DrillID, session: DrillSession?, fieldCount: Int, locale: Locale, trialTimes: [Double],
       timingMethod: TimingMethod?) {
    performedAt = session?.performedAt ?? .now
    notes = session?.notes ?? ""
    method = session?.timingMethod ?? timingMethod

    func timeText(_ time: Double) -> String {
      time.formatted(.number.locale(locale).grouping(.never).precision(.significantDigits(1...17)))
    }

    func countText(_ count: Int) -> String {
      count.formatted(.number.locale(locale).grouping(.never))
    }

    switch session?.input {
    case .sprint(let times, _):
      numbers = times.map(timeText)
    case .juggling(let touches):
      numbers = [countText(touches)]
    case .slalom(let trials):
      numbers = trials.flatMap { [timeText($0.seconds), countText($0.coneTouches)] }
    case .firstTouch(let left, let right):
      numbers = [countText(left), countText(right)]
    case .longPass(let points):
      passPoints = points.map(Optional.some)
    case .mile(let minutes, let seconds):
      numbers = [countText(minutes), timeText(seconds)]
    case .hits(let count):
      numbers = [countText(count)]
    case nil:
      numbers = Array(repeating: "", count: fieldCount)
      if drill == .longPass { passPoints = Array(repeating: nil, count: 10) }
      switch drill {
      case .sprint10, .sprint20:
        if !trialTimes.isEmpty && method == nil { method = .handTimed }
        for (index, time) in trialTimes.prefix(3).enumerated() {
          numbers[index] = timeText(time)
        }
      case .coneSlalom, .weakFootSlalom:
        for (index, time) in trialTimes.prefix(2).enumerated() {
          numbers[index * 2] = timeText(time)
        }
      case .mile:
        if let total = trialTimes.first, total.isFinite, total >= 0, total / 60 < Double(Int.max) {
          let remainder = (total.truncatingRemainder(dividingBy: 60) * 100).rounded() / 100
          numbers = [countText(Int(total / 60)), timeText(remainder)]
        } else if let total = trialTimes.first {
          numbers[1] = timeText(total)
        }
      case .juggling, .firstTouch, .longPass, .wallPassing, .targetShooting, .weakFootWallPassing:
        break
      }
    }
  }

  func input(for drill: DrillID, numbers: [AttemptNumber?]) -> DrillInput? {
    guard !numbers.contains(nil) else { return nil }
    switch drill {
    case .sprint10, .sprint20:
      guard let method else { return nil }
      return .sprint(times: numbers.compactMap { $0?.seconds }, method: method)
    case .juggling:
      guard let touches = numbers[0]?.count else { return nil }
      return .juggling(touches: touches)
    case .coneSlalom, .weakFootSlalom:
      guard let firstTime = numbers[0]?.seconds, let firstTouches = numbers[1]?.count,
            let secondTime = numbers[2]?.seconds, let secondTouches = numbers[3]?.count else { return nil }
      return .slalom(trials: [
        SlalomTrial(seconds: firstTime, coneTouches: firstTouches),
        SlalomTrial(seconds: secondTime, coneTouches: secondTouches)
      ])
    case .firstTouch:
      guard let left = numbers[0]?.count, let right = numbers[1]?.count else { return nil }
      return .firstTouch(left: left, right: right)
    case .longPass:
      guard !passPoints.contains(nil) else { return nil }
      return .longPass(points: passPoints.compactMap { $0 })
    case .mile:
      guard let minutes = numbers[0]?.count, let seconds = numbers[1]?.seconds else { return nil }
      return .mile(minutes: minutes, seconds: seconds)
    case .wallPassing, .weakFootWallPassing, .targetShooting:
      guard let count = numbers[0]?.count else { return nil }
      return .hits(count: count)
    }
  }
}

private enum AttemptNumber: Equatable {
  case whole(Int)
  case decimal(Double)

  var count: Int? {
    if case .whole(let count) = self { return count }
    return nil
  }

  var seconds: Double? {
    if case .decimal(let seconds) = self { return seconds }
    return nil
  }
}

private struct AttemptNumberField {
  let title: LocalizedStringKey
  let unit: LocalizedStringKey
  let rule: Rule

  var maximumCount: Int? {
    if case .boundedCount(let max) = rule { return max }
    return nil
  }

  enum Rule {
    case positiveSeconds, secondsBelowMinute, count, boundedCount(Int)
  }

  var isDecimal: Bool {
    switch rule {
    case .positiveSeconds, .secondsBelowMinute: true
    case .count, .boundedCount: false
    }
  }

  var guidance: LocalizedStringKey {
    switch rule {
    case .positiveSeconds: "Enter a time greater than zero."
    case .secondsBelowMinute: "Enter seconds from 0 to less than 60."
    case .count: "Enter a whole number of 0 or more."
    case .boundedCount(let max): "Enter a whole number from 0 to \(max)."
    }
  }

  func parse(_ text: String, locale: Locale) -> AttemptNumber? {
    #if DEBUG
    _ = Self.checkParsing
    #endif
    guard let normalized = Self.asciiNumber(text, separator: isDecimal ? locale.decimalSeparator?.first : nil) else {
      return nil
    }
    switch rule {
    case .positiveSeconds:
      guard let value = Double(normalized), value.isFinite, value > 0 else { return nil }
      return .decimal(value)
    case .secondsBelowMinute:
      guard let value = Double(normalized), value >= 0, value < 60 else { return nil }
      return .decimal(value)
    case .count:
      return Int(normalized).map(AttemptNumber.whole)
    case .boundedCount(let max):
      guard let value = Int(normalized), value <= max else { return nil }
      return .whole(value)
    }
  }

  private static func asciiNumber(_ text: String, separator: Character?) -> String? {
    var result = ""
    var hasSeparator = false
    var hasDigit = false
    for character in text.trimmingCharacters(in: .whitespacesAndNewlines) {
      if character == separator, !hasSeparator {
        result.append(".")
        hasSeparator = true
      } else if character.unicodeScalars.count == 1,
                character.unicodeScalars.first?.properties.numericType == .decimal,
                let digit = character.wholeNumberValue {
        result.append(String(digit))
        hasDigit = true
      } else {
        return nil
      }
    }
    return hasDigit ? result : nil
  }

  #if DEBUG
  private static let checkParsing: Void = {
    assert(asciiNumber("١٢٫٥", separator: "٫") == "12.5")
    assert(asciiNumber("1,5", separator: ",") == "1.5")
    assert(asciiNumber("1.234,50", separator: ",") == nil)
    assert(asciiNumber("1,5s", separator: ",") == nil)
    assert(asciiNumber("1,5", separator: nil) == nil)
  }()
  #endif

  static func fields(for drill: DrillID) -> [Self] {
    switch drill {
    case .sprint10, .sprint20:
      (1...3).map { Self(title: "Trial \($0) time", unit: "s", rule: .positiveSeconds) }
    case .juggling:
      [Self(title: "Consecutive touches", unit: "touches", rule: .count)]
    case .coneSlalom, .weakFootSlalom:
      (1...2).flatMap { trial in
        [
          Self(title: "Trial \(trial) time", unit: "s", rule: .positiveSeconds),
          Self(title: "Trial \(trial) cone touches", unit: "touches", rule: .count)
        ]
      }
    case .firstTouch:
      [
        Self(title: "Left successes", unit: "of 10", rule: .boundedCount(10)),
        Self(title: "Right successes", unit: "of 10", rule: .boundedCount(10))
      ]
    case .longPass:
      []
    case .mile:
      [Self(title: "Minutes", unit: "min", rule: .count), Self(title: "Seconds", unit: "s", rule: .secondsBelowMinute)]
    case .wallPassing, .weakFootWallPassing:
      [Self(title: "Accurate passes", unit: "of 20", rule: .boundedCount(20))]
    case .targetShooting:
      [Self(title: "Target hits", unit: "of 10", rule: .boundedCount(10))]
    }
  }
}
