import SwiftUI
import UniformTypeIdentifiers

struct AeroDataFile: FileDocument {
  static let readableContentTypes: [UTType] = [.json]
  let data: Data

  init(data: Data) {
    self.data = data
  }

  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else {
      throw CocoaError(.fileReadCorruptFile)
    }
    self.data = data
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }

  nonisolated static func read(from url: URL) throws -> Data {
    let accessed = url.startAccessingSecurityScopedResource()
    defer { if accessed { url.stopAccessingSecurityScopedResource() } }

    var coordinationError: NSError?
    var contents: Result<Data, Error>?
    NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
      contents = Result { try Data(contentsOf: readableURL) }
    }
    if let coordinationError { throw coordinationError }
    guard let contents else { throw CocoaError(.fileReadUnknown) }
    return try contents.get()
  }
}

struct SettingsDataSection: View {
  let store: AeroStore
  let reminders: ReminderSettings
  @State private var exportFile: AeroDataFile?
  @State private var isExporting = false
  @State private var confirmErase = false
  @State private var status: String?
  @State private var eraseIssue: String?

  var body: some View {
    Section("Backups") {
      Button(action: exportBackup) {
        Label("Export Backup", systemImage: "square.and.arrow.up")
      }
      .fileExporter(
        isPresented: $isExporting,
        document: exportFile,
        contentTypes: [.json],
        defaultFilename: "Aero Backup",
        onCompletion: finishExport,
        onCancellation: { exportFile = nil }
      )

      NavigationLink {
        AeroImportView(store: store)
      } label: {
        Label("Import Backup", systemImage: "square.and.arrow.down")
      }

      if let status {
        Text(status)
          .font(AeroTheme.body(.footnote))
          .foregroundStyle(AeroTheme.muted)
      }
    }
    .listRowBackground(AeroTheme.surface)

    Section("Local Data") {
      DisclosureGroup {
        Text("Export a backup first if you want to keep your profile and drill history.")
          .font(AeroTheme.body(.footnote))
          .foregroundStyle(AeroTheme.muted)
        Button("Erase All Local Data", role: .destructive) {
          confirmErase = true
        }
        .disabled(reminders.isBusy)
        if let eraseIssue {
          Text(eraseIssue)
            .font(AeroTheme.body(.footnote))
            .foregroundStyle(AeroTheme.muted)
        }
      } label: {
        Label("Erase Data", systemImage: "trash")
      }
      .alert("Erase All Local Data?", isPresented: $confirmErase) {
        Button("Erase All Data", role: .destructive, action: erase)
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This permanently deletes your profile and drill history from this device and turns off your daily reminder. Exported backups aren’t deleted.")
      }
    }
    .listRowBackground(AeroTheme.surface)
  }

  private func exportBackup() {
    status = nil
    do {
      exportFile = AeroDataFile(data: try store.exportData())
      isExporting = true
    } catch {
      status = String(localized: "Couldn’t prepare a backup. \(error.localizedDescription)")
    }
  }

  private func finishExport(_ result: Result<URL, Error>) {
    exportFile = nil
    if case .failure(let error) = result {
      status = String(localized: "Couldn’t save the backup. \(error.localizedDescription)")
    }
  }

  private func erase() {
    eraseIssue = nil
    guard !reminders.isBusy else {
      eraseIssue = String(localized: "Wait for the reminder to finish updating, then try again.")
      return
    }
    do {
      try store.erase()
      UserDefaults.standard.removeObject(forKey: TrainingObjective.storageKey)
      UserDefaults.standard.removeObject(forKey: TrainingRun.storageKey)
      reminders.disable(resetTime: true)
    } catch {
      eraseIssue = String(localized: "Couldn’t delete your data. \(error.localizedDescription)")
    }
  }
}

private struct AeroImportView: View {
  let store: AeroStore
  @State private var isChoosingFile = false
  @State private var isImporting = false
  @State private var confirmReplacement = false
  @State private var selectedFile: URL?
  @State private var status: String?

  var body: some View {
    Form {
      Section {
        Button {
          isChoosingFile = true
        } label: {
          Label("Choose Backup File", systemImage: "folder")
        }
        .disabled(isImporting)
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.json], onCompletion: chooseFile)
      } footer: {
        Text("Importing replaces your current profile and drill history. Export a backup first if you want to keep them.")
      }
      .listRowBackground(AeroTheme.surface)

      if let selectedFile {
        Section("Selected Backup") {
          Text(selectedFile.lastPathComponent)
          if isImporting {
            Label("Importing Backup…", systemImage: "hourglass")
              .foregroundStyle(AeroTheme.muted)
          } else {
            Button("Replace Local Data", role: .destructive) {
              confirmReplacement = true
            }
          }
        }
        .listRowBackground(AeroTheme.surface)
      }

      if let status {
        Section {
          Text(status)
            .font(AeroTheme.body(.footnote))
            .foregroundStyle(AeroTheme.muted)
        }
        .listRowBackground(AeroTheme.surface)
      }
    }
    .aeroSettingsForm()
    .alert("Replace Local Data?", isPresented: $confirmReplacement) {
      Button("Replace Data", role: .destructive) {
        status = nil
        isImporting = true
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Your current profile and drill history will be replaced by the selected backup.")
    }
    .navigationTitle("Import Backup")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: isImporting) {
      if isImporting, let selectedFile { await importBackup(selectedFile) }
    }
    .onDisappear { isImporting = false }
  }

  private func chooseFile(_ result: Result<URL, Error>) {
    switch result {
    case .success(let url):
      selectedFile = url
      status = nil
    case .failure(let error):
      selectedFile = nil
      status = String(localized: "Couldn’t select a backup. \(error.localizedDescription)")
    }
  }

  private func importBackup(_ url: URL) async {
    defer { if !Task.isCancelled { isImporting = false } }
    do {
      let data = try await Task.detached(priority: .userInitiated) { try AeroDataFile.read(from: url) }.value
      try Task.checkCancellation()
      try store.importData(data)
      UserDefaults.standard.removeObject(forKey: TrainingRun.storageKey)
      selectedFile = nil
      status = String(localized: "Backup imported.")
    } catch {
      guard !Task.isCancelled else { return }
      status = String(localized: "Couldn’t import the backup. \(error.localizedDescription)")
    }
  }
}
