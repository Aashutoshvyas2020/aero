import SwiftUI

struct WeeklyDrillPickerView: View {
  let equipment: Set<TrainingEquipment>
  let excluding: Set<DrillID>
  let minutes: Int
  let selected: DrillID?
  let choose: (DrillID) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var searchText = ""

  private var drills: [DrillID] {
    DrillID.allCases.filter { id in
      id.isAvailable(with: equipment) && !excluding.contains(id) && id.minutes <= minutes
        && (searchText.isEmpty || (DashboardCatalog.byID[id]?.title.localizedCaseInsensitiveContains(searchText) ?? false))
    }
  }

  var body: some View {
    NavigationStack {
      List(drills, id: \.self) { id in
        Button {
          choose(id)
          dismiss()
        } label: {
          HStack(spacing: 12) {
            CourseMap(drill: id, progress: 1)
              .padding(6).frame(width: 68, height: 54)
              .background(AeroTheme.ink, in: .rect(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
              Text(DashboardCatalog.byID[id]?.title ?? id.rawValue)
                .font(.headline)
                .foregroundStyle(AeroTheme.text)
              Text(DashboardCatalog.byID[id]?.equipment ?? "")
                .font(.footnote)
                .foregroundStyle(AeroTheme.muted)
            }
            Spacer()
            Text("\(id.minutes) min").font(.caption.weight(.semibold))
          }
          .frame(minHeight: 48)
          .contentShape(.rect)
        }
        .listRowBackground(AeroTheme.surface)
        .buttonStyle(.plain)
        .accessibilityLabel("\(DashboardCatalog.byID[id]?.title ?? id.rawValue), \(id.minutes) minutes")
        .accessibilityHint(DashboardCatalog.byID[id]?.equipment ?? "")
      }
      .overlay {
        if drills.isEmpty {
          ContentUnavailableView("No matching drills", systemImage: "magnifyingglass",
                                 description: Text("Check your equipment, remaining minutes or search."))
        }
      }
      .scrollContentBackground(.hidden)
      .background(AeroTheme.background)
      .searchable(text: $searchText, prompt: "Search drills")
      .navigationTitle(selected == nil ? "Add drill" : "Replace drill")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
  }
}
