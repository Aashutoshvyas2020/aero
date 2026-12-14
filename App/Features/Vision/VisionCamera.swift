@preconcurrency import AVFoundation
import SwiftUI

@MainActor @Observable
final class VisionCamera {
  static let cueDelay = 1.5
  private let capture = Capture()
  private(set) var elapsed = 0.0
  private var rotation: CGFloat = 90
  var aspectRatio: CGFloat { rotation == 90 || rotation == 270 ? 9 / 16 : 16 / 9 }
  fileprivate var session: AVCaptureSession { capture.session }

  fileprivate func orient(_ angle: CGFloat) {
    if rotation != angle { rotation = angle }
  }

  func prepare(for setup: VisionSetup) async throws {
    guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil else {
      throw CameraError.unavailable
    }
    guard await AVCaptureDevice.requestAccess(for: .video) else { throw CameraError.permission }
    try Task.checkCancellation()
    try await capture.open(mile: setup.drill == .mile)
    if Task.isCancelled { close(); throw CancellationError() }
  }

  func record(to url: URL, setup: VisionSetup, onReady: @escaping @MainActor () -> Void) async throws {
    elapsed = 0
    let timer = Task {
      var gaveCue = false
      while !Task.isCancelled {
        if let start = capture.startedAt {
          let duration = start.duration(to: .now).components
          elapsed = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
          if !gaveCue && elapsed >= Self.cueDelay {
            gaveCue = true
            onReady()
          }
        }
        try await Task.sleep(for: .milliseconds(gaveCue ? 250 : 50))
      }
    }
    defer { timer.cancel() }
    let limit = setup.drill == .mile ? 3600 : setup.trials > 1 ? 45 : 600
    try await withTaskCancellationHandler {
      try Task.checkCancellation()
      try await capture.record(url: url, rotation: rotation, limit: limit)
    } onCancel: { [capture] in capture.stop(close: true) }
  }

  func stop() { capture.stop(close: false) }
  func close() { capture.stop(close: true) }
}

private enum CameraError: LocalizedError {
  case permission, unavailable
  var errorDescription: String? {
    switch self {
    case .permission: "Allow camera access in Settings, or choose a video from Files."
    case .unavailable: "The rear camera isn’t available. Choose a video from Files or log manually."
    }
  }
}

// Serialize session configuration and recording. Preview attachment stays on the main actor.
private final class Capture: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
  let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "Aero.Vision.Capture")
  private let output = AVCaptureMovieFileOutput()
  private var completion: CheckedContinuation<Void, Error>?
  @MainActor private(set) var startedAt: ContinuousClock.Instant?

  func open(mile: Bool) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      queue.async { [self] in
        do {
          if session.inputs.isEmpty {
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
              throw CameraError.unavailable
            }
            let input = try AVCaptureDeviceInput(device: device)
            session.sessionPreset = mile ? .hd1280x720 : .hd1920x1080
            guard session.canAddInput(input) else { throw CameraError.unavailable }
            session.addInput(input)
            guard session.canAddOutput(output) else {
              session.removeInput(input)
              throw CameraError.unavailable
            }
            session.addOutput(output)
            output.minFreeDiskSpaceLimit = 150_000_000
          }
          session.startRunning()
          guard session.isRunning else { throw CameraError.unavailable }
          continuation.resume()
        } catch { continuation.resume(throwing: error) }
      }
    }
  }

  func record(url: URL, rotation: CGFloat, limit: Int) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      queue.async { [self] in
        guard session.isRunning, completion == nil, let connection = output.connection(with: .video),
              connection.isVideoRotationAngleSupported(rotation) else {
          continuation.resume(throwing: CameraError.unavailable)
          return
        }
        connection.videoRotationAngle = rotation
        output.maxRecordedDuration = CMTime(value: Int64(limit), timescale: 1)
        completion = continuation
        output.startRecording(to: url, recordingDelegate: self)
      }
    }
  }

  func stop(close: Bool) {
    queue.async { [self] in
      if output.isRecording { output.stopRecording() }
      if close && session.isRunning { session.stopRunning() }
    }
  }

  func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
    Task { @MainActor in startedAt = .now }
  }

  func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
                  from connections: [AVCaptureConnection], error: Error?) {
    Task { @MainActor in startedAt = nil }
    queue.async { [self] in
      defer { completion = nil }
      if let error, (error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool != true {
        completion?.resume(throwing: error)
      } else { completion?.resume() }
    }
  }
}

struct VisionCameraPreview: UIViewRepresentable {
  let camera: VisionCamera

  final class Surface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    weak var camera: VisionCamera?

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let orientation = window?.windowScene?.effectiveGeometry.interfaceOrientation,
            let connection = preview.connection else { return }
      let angle: CGFloat = switch orientation {
      case .landscapeLeft: 180
      case .landscapeRight: 0
      case .portraitUpsideDown: 270
      default: 90
      }
      if connection.isVideoRotationAngleSupported(angle) {
        connection.videoRotationAngle = angle
        camera?.orient(angle)
      }
    }
  }

  func makeUIView(context: Context) -> Surface {
    let view = Surface()
    view.camera = camera
    view.preview.session = camera.session
    view.preview.videoGravity = .resizeAspect
    return view
  }

  func updateUIView(_ view: Surface, context: Context) { view.setNeedsLayout() }
}
