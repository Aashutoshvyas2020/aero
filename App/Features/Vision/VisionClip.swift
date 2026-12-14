import AVFoundation
import SwiftUI

struct VisionClip: Sendable {
  let url: URL
  let aspect: CGFloat
  let offset: Double
  let duration: Double
  let frameInterval: Double

  private static let folder = URL.temporaryDirectory.appending(path: "AeroVision", directoryHint: .isDirectory)

  static func clearInterruptedRecordings() {
    guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
    for url in files where UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil {
      try? FileManager.default.removeItem(at: url)
    }
  }

  static func destination(extension suffix: String = "mov") throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                             attributes: [.protectionKey: FileProtectionType.complete])
    return folder.appending(path: UUID().uuidString).appendingPathExtension(suffix)
  }

  // Only the private copy belongs to Aero. Never move or delete the selected file.
  static func copyVideo(_ source: URL) async throws -> URL {
    let task = Task.detached(priority: .userInitiated) {
      let accessed = source.startAccessingSecurityScopedResource()
      defer { if accessed { source.stopAccessingSecurityScopedResource() } }
      let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
      guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ClipError.unreadable }
      let url = try destination(extension: source.pathExtension.isEmpty ? "mov" : source.pathExtension)
      do {
        try Task.checkCancellation()
        try FileManager.default.copyItem(at: source, to: url)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        try Task.checkCancellation()
        return url
      } catch {
        try? FileManager.default.removeItem(at: url)
        throw error
      }
    }
    return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
  }

  init(url: URL) async throws {
    let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw ClipError.unreadable }
    let (size, transform, range, rate) = try await video.load(.naturalSize, .preferredTransform, .timeRange, .nominalFrameRate)
    let upright = CGRect(origin: .zero, size: size).applying(transform)
    guard upright.width.isFinite, upright.height.isFinite, upright.width > 0, upright.height > 0,
          range.start.isNumeric, range.duration.isNumeric,
          range.duration.seconds > 0, rate.isFinite, rate > 0 else { throw ClipError.unreadable }
    self.url = url
    aspect = upright.width / upright.height
    offset = range.start.seconds
    duration = range.duration.seconds
    frameInterval = 1 / Double(rate)
  }

  private enum ClipError: LocalizedError {
    case unreadable
    var errorDescription: String? { "Choose a playable video at normal speed, or record a new one." }
  }
}

struct FrozenPreview: UIViewRepresentable {
  let player: AVPlayer

  final class Surface: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var video: AVPlayerLayer { layer as! AVPlayerLayer }
  }

  func makeUIView(context: Context) -> Surface { Surface() }
  func updateUIView(_ view: Surface, context: Context) { view.video.player = player }
}
