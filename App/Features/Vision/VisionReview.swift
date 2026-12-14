import AVKit
import SwiftUI

struct VisionReview: View {
  let setup: VisionSetup
  let clip: VisionClip
  let player: AVPlayer
  @State var estimate: VisionEstimate
  let lastTrial: Bool
  let confirm: (VisionEstimate) -> Void
  let retry: () -> Void
  @State private var adjusting = false
  @State private var pass = 0
  @State private var editingFinish = false
  @State private var scrubbingTime = 0.0
  @FocusState private var typing: Bool
  @Environment(\.verticalSizeClass) private var verticalSize
  @State private var seeking = false
  @State private var seekID = 0

  private var elapsed: Double? {
    guard let start = estimate.start, let finish = estimate.finish,
          start >= 0, finish <= clip.duration, finish - start >= 0.01 else { return nil }
    return finish - start
  }

  private var ready: Bool {
    switch setup.drill {
    case .sprint10, .sprint20, .mile: elapsed != nil
    case .coneSlalom, .weakFootSlalom: elapsed != nil && valid(estimate.count, upTo: 6)
    case .firstTouch: valid(estimate.count, upTo: 10) && valid(estimate.rightCount, upTo: 10)
    case .longPass: estimate.points.count == 10
    case .wallPassing, .weakFootWallPassing: valid(estimate.count, upTo: 20)
    case .targetShooting: valid(estimate.count, upTo: 10)
    case .juggling: valid(estimate.count, upTo: Int.max)
    }
  }

  private func valid(_ number: Int?, upTo limit: Int) -> Bool {
    guard let number else { return false }
    return (0...limit).contains(number)
  }

  var body: some View {
    Group {
      if verticalSize == .compact {
        HStack(spacing: 0) {
          replay.padding(.leading, 12).padding(.bottom, 12)
          ScrollView { controls; actions }
        }
      } else {
        ScrollView {
          VStack(spacing: 0) {
            replay.aspectRatio(max(clip.aspect, 1.15), contentMode: .fit)
              .padding(.horizontal, AeroTheme.gutter)
            controls
          }
          .frame(maxWidth: 600).frame(maxWidth: .infinity)
        }.safeAreaInset(edge: .bottom, spacing: 0) { actions }
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done") { typing = false }
      }
    }
    .task(id: adjusting) {
      guard setup.timed, adjusting else { return }
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        let current = player.currentTime().seconds - clip.offset
        if current.isFinite && !seeking { scrubbingTime = min(clip.duration, max(0, current)) }
      }
    }
    .onAppear {
      if setup.timed && elapsed == nil { adjusting = true }
      if setup.drill != .longPass { seek(estimate.start ?? max(0, (estimate.events.first ?? 0) - 0.5)) }
    }
  }

  private var replay: some View {
    VideoPlayer(player: player)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(.black).clipShape(.rect(cornerRadius: 18))
      .accessibilityLabel("Attempt replay")
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Check your result").font(AeroTheme.display(.title))
      if let warning = estimate.warning {
        Label(warning, systemImage: "exclamationmark.triangle")
          .font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: 14) {
        if setup.timed { timeReview }
        switch setup.drill {
        case .coneSlalom, .weakFootSlalom:
          countEditor("Cones touched", value: $estimate.count, limit: 6)
          Text("Aero adds 0.25 s per cone.").font(.footnote).foregroundStyle(AeroTheme.muted)
        case .juggling: countEditor("Best streak", value: $estimate.count)
        case .wallPassing, .weakFootWallPassing: countEditor("Hits out of 20", value: $estimate.count, limit: 20)
        case .targetShooting: countEditor("Hits out of 10", value: $estimate.count, limit: 10)
        case .firstTouch:
          countEditor("Left out of 10", value: $estimate.count, limit: 10)
          countEditor("Right out of 10", value: $estimate.rightCount, limit: 10)
        case .longPass: passEditor
        default: EmptyView()
        }
      }.aeroCard()
      Text("Video estimate · Check the full attempt before you confirm.")
        .font(.footnote).foregroundStyle(AeroTheme.muted)
    }
    .padding(AeroTheme.gutter)
  }

  private var actions: some View {
    VStack(spacing: 2) {
      Button(lastTrial ? "Confirm and save" : "Confirm run") {
        player.pause()
        confirm(estimate)
      }.buttonStyle(AeroButtonStyle()).disabled(!ready)
      Button("Try again", action: retry).font(.headline).frame(minHeight: 44)
    }
    .frame(maxWidth: 560).padding(.horizontal, AeroTheme.gutter).padding(.top, 10)
    .background(AeroTheme.background)
  }

  private func countEditor(_ label: String, value: Binding<Int?>, limit: Int = .max) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(AeroTheme.muted)
      HStack(spacing: 14) {
        TextField("—", text: Binding(
          get: { value.wrappedValue?.formatted(.number.grouping(.never)) ?? "" },
          set: { text in
            value.wrappedValue = text.allSatisfy(\.isWholeNumber)
              ? try? Int(text, format: .number.grouping(.never), lenient: false) : nil
          }
        ))
        .keyboardType(.numberPad).focused($typing)
        .font(.largeTitle.monospacedDigit().bold()).accessibilityLabel(label)
        Stepper(label) {
          if (value.wrappedValue ?? 0) < limit { value.wrappedValue = (value.wrappedValue ?? 0) + 1 }
        } onDecrement: {
          value.wrappedValue = max(0, (value.wrappedValue ?? 1) - 1)
        }
        .labelsHidden().accessibilityValue(value.wrappedValue.map(String.init) ?? "Not set")
      }
      if let count = value.wrappedValue, count > limit {
        Text("Enter 0 to \(limit).").font(.footnote).foregroundStyle(AeroTheme.accent)
      }
    }
  }

  private var passEditor: some View {
    VStack(spacing: 10) {
      HStack {
        Button("Previous") { pass -= 1 }.disabled(pass == 0).frame(minHeight: 44)
        Spacer()
        Text("Pass \(pass + 1) of 10").font(.headline)
        Spacer()
        Button("Next") { pass += 1 }.disabled(pass >= min(9, estimate.points.count)).frame(minHeight: 44)
      }
      Text("Where did it land?").font(.subheadline)
      HStack {
        ForEach([8, 4, 2, 0], id: \.self) { points in
          let selected = estimate.points.indices.contains(pass) && estimate.points[pass] == points
          Button {
            if estimate.points.indices.contains(pass) { estimate.points[pass] = points }
            else { estimate.points.append(points) }
            if pass < 9 { pass += 1 }
          } label: {
            Text(points == 0 ? "Miss" : points == 8 ? "3 yd" : points == 4 ? "6 yd" : "9 yd")
              .font(.headline).frame(maxWidth: .infinity, minHeight: 46)
              .foregroundStyle(selected ? AeroTheme.ink : AeroTheme.text)
              .background(selected ? AeroTheme.actionFill : AeroTheme.elevated, in: .rect(cornerRadius: 12))
          }.accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      Text("\(estimate.points.reduce(0, +)) points · \(estimate.points.count) of 10 marked").font(.subheadline)
    }
    .onChange(of: pass, initial: true) { _, index in
      if estimate.events.indices.contains(index) { seek(max(0, estimate.events[index] - 0.45)) }
    }
  }

  private var timeReview: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let elapsed {
        Text(Duration.seconds(elapsed).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1, fractionalSecondsLength: 2))))
          .font(.largeTitle.bold().monospacedDigit()).minimumScaleFactor(0.65).lineLimit(1)
      }
      DisclosureGroup("Check start and finish", isExpanded: $adjusting) {
        VStack(spacing: 10) {
          Picker("Frame", selection: $editingFinish) {
            Text("Start").tag(false)
            Text("Finish").tag(true)
          }.pickerStyle(.segmented)
          .onChange(of: editingFinish) { _, finish in
            seek(finish ? estimate.finish ?? max(0, clip.duration - clip.frameInterval) : estimate.start ?? 0)
          }
          HStack {
            Button("Back a frame", systemImage: "chevron.left") { step(-1) }
              .labelStyle(.iconOnly).frame(width: 44, height: 44)
            Slider(value: Binding(get: { scrubbingTime }, set: { seek($0) }), in: 0...clip.duration)
              .accessibilityLabel("Video time")
            Button("Forward a frame", systemImage: "chevron.right") { step(1) }
              .labelStyle(.iconOnly).frame(width: 44, height: 44)
          }
          Button(editingFinish ? "Set finish here" : "Set start here") {
            player.pause()
            let current = player.currentTime().seconds - clip.offset
            guard current.isFinite else { return }
            if editingFinish { estimate.finish = max(0, min(clip.duration, current)) }
            else { estimate.start = max(0, current); editingFinish = true }
          }.buttonStyle(.bordered).frame(minHeight: 44).disabled(seeking)
          if elapsed == nil {
            Text("Choose a start, then a later finish.").font(.footnote)
          }
        }.padding(.top, 12)
      }
    }
  }

  private func step(_ frames: Int) {
    player.pause()
    player.currentItem?.step(byCount: frames)
  }

  private func seek(_ seconds: Double) {
    player.pause()
    scrubbingTime = min(max(0, clip.duration - clip.frameInterval), max(0, seconds))
    let time = CMTime(seconds: clip.offset + scrubbingTime, preferredTimescale: 60_000)
    seekID += 1
    seeking = true
    player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [seekID] _ in
      Task { @MainActor in
        if seekID == self.seekID { seeking = false }
      }
    }
  }
}
