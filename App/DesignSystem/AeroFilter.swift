import SwiftUI

struct AeroFilter: View {
  @Binding var selection: Attribute?

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        chip("All", attribute: nil)
        ForEach(Attribute.allCases) { attribute in
          chip(attribute.title, attribute: attribute)
        }
      }
      .padding(.vertical, 2)
    }
    .scrollIndicators(.hidden)
    .sensoryFeedback(.selection, trigger: selection)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Filter by attribute")
  }

  private func chip(_ title: String, attribute: Attribute?) -> some View {
    let selected = selection == attribute
    return Button {
      selection = attribute
    } label: {
      Text(title)
        .font(AeroTheme.body(.footnote, weight: .semibold))
        .foregroundStyle(selected ? AeroTheme.ink : AeroTheme.text)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(selected ? AeroTheme.actionFill : AeroTheme.surface, in: .rect(cornerRadius: AeroTheme.controlRadius))
        .overlay {
          RoundedRectangle(cornerRadius: AeroTheme.controlRadius)
            .strokeBorder(AeroTheme.border, lineWidth: selected ? 0 : 1)
        }
        .contentShape(.rect(cornerRadius: AeroTheme.controlRadius))
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
