import SwiftUI

extension VisionSetup {
  init(for drill: DrillID) {
    self.init(drill: drill)
    switch drill {
    case .wallPassing, .weakFootWallPassing, .targetShooting:
      first = FieldPoint(0.3, 0.3)
      second = FieldPoint(0.7, 0.75)
    case .longPass:
      first = FieldPoint(0.5, 0.58)
      second = FieldPoint(0.77, 0.58)
    case .mile:
      first = FieldPoint(0.5, 0.78)
    default: break
    }
  }

  var isSlalom: Bool { drill == .coneSlalom || drill == .weakFootSlalom }
  var needsFoot: Bool { drill == .wallPassing || drill == .weakFootWallPassing || drill == .weakFootSlalom }
  var trials: Int {
    switch drill {
    case .sprint10, .sprint20: 3
    case .coneSlalom, .weakFootSlalom: 2
    default: 1
    }
  }
  var timed: Bool { trials > 1 || drill == .mile }

  var headline: String {
    switch drill {
    case .sprint10: "Run 10 metres."
    case .sprint20: "Run 20 metres."
    case .juggling: "Keep the ball up."
    case .coneSlalom, .weakFootSlalom: "Weave through 6 cones."
    case .firstTouch: "One touch to each side."
    case .wallPassing, .weakFootWallPassing: "Hit the wall target."
    case .targetShooting: "Pick a corner. Shoot 10."
    case .longPass: "Land 10 passes."
    case .mile: "Run a measured mile."
    }
  }

  var instruction: String {
    switch drill {
    case .sprint10, .sprint20: "Mark both ends. Stand still at the start, then sprint past the finish."
    case .juggling: "Use both feet. Stop when the ball touches the ground or anything else."
    case .coneSlalom: "Space the cones 2 m apart. Dribble from the first to the last."
    case .weakFootSlalom: "Space the cones 2 m apart. Use only your weak foot."
    case .firstTouch: "Stand in a 5 yd square. Have a partner serve 10 balls for each corner."
    case .wallPassing: "Stand 5 m back. Pass 20 times with your strong foot at a 1 m target."
    case .weakFootWallPassing: "Stand 5 m back. Pass 20 times with your weak foot at a 1 m target."
    case .targetShooting: "Mark a high or low target four steps wide. Shoot from 16.4 m away."
    case .longPass: "Mark 3, 6 and 9 yd rings. Pass from 30–40 yd away."
    case .mile: "Start and finish at the same line. Choose how many times you’ll come back past it."
    }
  }

  var placement: String {
    switch drill {
    case .sprint10, .sprint20: "Set the phone sideways, facing the whole lane."
    case .coneSlalom, .weakFootSlalom: "Face the middle cone pair from the side. Keep all six cones in view."
    case .juggling: "Face the phone. Keep your feet and the ball in view."
    case .firstTouch: "Show both corners. Keep only the receiver in view."
    case .wallPassing, .weakFootWallPassing: "Show your feet and the wall from the side."
    case .longPass: "Aim down at the landing rings, clear of the ball."
    case .targetShooting: "Show your feet and the full goal. Keep the phone out of the shot’s path."
    case .mile: "Aim across the line. Run past in the same direction each time."
    }
  }

  var alignment: String {
    switch drill {
    case .sprint10, .sprint20: "Drag each dot to line up the start and finish."
    case .coneSlalom, .weakFootSlalom: "Drag the dots onto the first and last cones."
    case .firstTouch: "Put a dot on each receiving corner."
    case .wallPassing, .weakFootWallPassing, .targetShooting: "Fit the box to your target."
    case .longPass: "Match the middle and outside edge."
    case .mile: "Drag the dot to line up your finish."
    case .juggling: placement
    }
  }

  var validMarkers: Bool {
    switch drill {
    case .juggling, .mile: true
    case .wallPassing, .weakFootWallPassing, .targetShooting:
      abs(first.x - second.x) > 0.025 && abs(first.y - second.y) > 0.025
    case .longPass: imageDistance(first, second) > 0.04
    case .firstTouch: second.x - first.x > 0.05
    default: abs(first.x - second.x) > 0.12
    }
  }
}

struct VisionGuides: View {
  @Binding var setup: VisionSetup
  let editing: Bool

  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      let a = position(setup.first, in: size)
      let b = position(setup.second, in: size)
      ZStack {
        Canvas { context, _ in
          let style = StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5])
          let bounds = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
          var path = Path()
          switch setup.drill {
          case .wallPassing, .weakFootWallPassing, .targetShooting:
            path.addRect(bounds)
            context.fill(path, with: .color(AeroTheme.actionFill.opacity(0.16)))
          case .longPass:
            let radius = hypot(a.x - b.x, a.y - b.y)
            for factor in [1.0, 2.0 / 3, 1.0 / 3] {
              let r = radius * factor
              path.addEllipse(in: CGRect(x: a.x - r, y: a.y - r, width: 2 * r, height: 2 * r))
            }
          case .firstTouch:
            let r = setup.cornerRadius * size.height
            for point in [a, b] {
              path.addEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r))
            }
          case .coneSlalom, .weakFootSlalom:
            for i in 1...4 {
              let ratio = CGFloat(i) / 5
              let point = CGPoint(x: a.x + (b.x - a.x) * ratio, y: a.y + (b.y - a.y) * ratio)
              context.fill(Path(ellipseIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)), with: .color(AeroTheme.actionFill))
            }
            fallthrough
          case .sprint10, .sprint20, .mile:
            for point in setup.drill == .mile ? [a] : [a, b] {
              path.move(to: CGPoint(x: point.x, y: 0))
              path.addLine(to: CGPoint(x: point.x, y: size.height))
            }
          case .juggling: break
          }
          context.stroke(path, with: .color(.black.opacity(0.5)), lineWidth: 3)
          context.stroke(path, with: .color(.white), style: style)
        }
        .allowsHitTesting(false)
        if editing, setup.drill != .juggling {
          marker(labels.0, point: $setup.first, size: size)
          if setup.drill != .mile { marker(labels.1, point: $setup.second, size: size) }
        }
      }
    }
    .coordinateSpace(name: "field")
    .allowsHitTesting(editing)
  }

  private var labels: (String, String) {
    switch setup.drill {
    case .firstTouch: ("Left", "Right")
    case .longPass: ("Centre", "Edge")
    case .mile: ("Line", "")
    case .wallPassing, .weakFootWallPassing, .targetShooting: ("1", "2")
    default: ("Start", "Finish")
    }
  }

  private func position(_ point: FieldPoint, in size: CGSize) -> CGPoint {
    CGPoint(x: point.x * size.width, y: point.y * size.height)
  }

  private func marker(_ name: String, point: Binding<FieldPoint>, size: CGSize) -> some View {
    let center = position(point.wrappedValue, in: size)
    func move(_ x: Double, _ y: Double) {
      point.wrappedValue = FieldPoint(min(0.99, max(0.01, x)), min(0.99, max(0.01, y)))
    }
    return Circle().fill(AeroTheme.actionFill).stroke(.white, lineWidth: 2)
      .frame(width: 19, height: 19)
      .frame(width: 48, height: 48)
      .contentShape(.rect)
      .overlay {
        Text(name).font(.caption.bold()).foregroundStyle(.white).fixedSize()
          .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.76), in: .capsule)
          .offset(x: min(max(32 - center.x, 0), size.width - center.x - 32), y: center.y < 42 ? 26 : -26)
      }
      .position(center)
      .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("field")).onChanged { drag in
        guard size.width > 0, size.height > 0 else { return }
        move(drag.location.x / size.width, drag.location.y / size.height)
      })
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(name) marker")
      .accessibilityValue("\(Int(point.wrappedValue.x * 100)) percent across, \(Int(point.wrappedValue.y * 100)) percent down")
      .accessibilityAdjustableAction { direction in
        move(point.wrappedValue.x + (direction == .increment ? 0.02 : -0.02), point.wrappedValue.y)
      }
      .accessibilityAction(named: "Move up") { move(point.wrappedValue.x, point.wrappedValue.y - 0.02) }
      .accessibilityAction(named: "Move down") { move(point.wrappedValue.x, point.wrappedValue.y + 0.02) }
  }
}
