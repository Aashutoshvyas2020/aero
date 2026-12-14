import AVFoundation
import CoreGraphics
import CoreImage
import CoreVideo
import ImageIO
import Vision

enum VisionMovie {
  private typealias BallHit = (center: FieldPoint, radius: Double)

  private struct BallSample: Sendable {
    let time: Double
    let center: FieldPoint
    let radius: Double
  }

  private struct BallTrack: Sendable {
    var previous: BallSample?
    var latest: BallSample?

    mutating func append(_ sample: BallSample) {
      previous = latest
      latest = sample
    }
  }

  private struct PoseSample: Sendable {
    var frame: VisionFrame
    let playerRegions: [CGRect]
  }

  private enum MovieError: LocalizedError {
    case noVideoTrack
    case cannotRead(String)
    case noFrames
    case invalidImage

    var errorDescription: String? {
      switch self {
      case .noVideoTrack:
        "Video has no readable video track."
      case .cannotRead(let reason):
        "Could not read video: \(reason)"
      case .noFrames:
        "Video contains no analyzable frames."
      case .invalidImage:
        "Video frame could not be prepared for analysis."
      }
    }
  }

  nonisolated static func analyze(
    url: URL,
    setup: VisionSetup,
    progress: @escaping @MainActor @Sendable (Double) -> Void
  ) async throws -> VisionEstimate {
    let worker = Task.detached(priority: .userInitiated) {
      try await Self.process(url: url, setup: setup, progress: progress)
    }
    return try await withTaskCancellationHandler {
      try await worker.value
    } onCancel: {
      worker.cancel()
    }
  }

  private nonisolated static func process(
    url: URL,
    setup: VisionSetup,
    progress: @escaping @MainActor @Sendable (Double) -> Void
  ) async throws -> VisionEstimate {
    let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    let tracks = try await asset.load(.tracks)
    guard let videoTrack = tracks.first(where: { $0.mediaType == .video }) else {
      throw MovieError.noVideoTrack
    }
    let (preferredTransform, range) = try await videoTrack.load(.preferredTransform, .timeRange)
    let durationSeconds = range.duration.seconds
    guard range.start.isNumeric, durationSeconds.isFinite, durationSeconds > 0 else { throw MovieError.noFrames }
    try Task.checkCancellation()
    await progress(0)

    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: videoTrack,
      outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    )
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else {
      throw MovieError.cannotRead("Video reader cannot add its video output.")
    }
    reader.add(output)
    guard reader.startReading() else {
      throw MovieError.cannotRead(reader.error?.localizedDescription ?? "Reader did not start.")
    }
    defer {
      if reader.status == .reading { reader.cancelReading() }
    }

    let context = CIContext(options: [.cacheIntermediates: false])
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let request = VNDetectHumanBodyPoseRequest()

    let usesBall = setup.drill != .sprint10 && setup.drill != .sprint20 && setup.drill != .mile
    let detector: BallDetector?
    if usesBall {
      detector = try BallDetector()
    } else {
      detector = nil
    }

    let interval = sampleInterval(for: setup.drill)
    let fullScanStride = max(1, Int((0.35 / interval).rounded()))
    var frames: [VisionFrame] = []
    var track = BallTrack()
    var lastSample: CMSampleBuffer?
    var lastSampleTime: Double?
    var lastAnalyzedTime: Double?
    var nextSampleTime = 0.0
    var sampleIndex = 0
    var lastProgressTime = 0.0
    var lastProgressValue = 0.0
    var uprightBuffer: CVPixelBuffer?

    func analyzeFrame(_ sample: CMSampleBuffer, time: Double) throws {
      try autoreleasepool {
        let scaledFrame = try makeUprightBuffer(
          from: sample, transform: preferredTransform, context: context,
          colorSpace: colorSpace, reusableBuffer: &uprightBuffer
        )
        var pose = try poseSample(in: scaledFrame, at: time, request: request)
        if let detector,
           let hit = try detectBall(using: detector, in: scaledFrame, playerRegions: pose.playerRegions,
                                    time: time, track: track, sampleIndex: sampleIndex, fullScanStride: fullScanStride) {
          pose.frame.ball = hit.center
          pose.frame.ballRadius = hit.radius
          track.append(BallSample(time: time, center: hit.center, radius: hit.radius))
        }
        frames.append(pose.frame)
        lastAnalyzedTime = time
        sampleIndex += 1
      }
    }

    while let sample = output.copyNextSampleBuffer() {
      try Task.checkCancellation()
      let presentationTime = CMSampleBufferGetPresentationTimeStamp(sample)
      guard presentationTime.isValid, presentationTime.isNumeric else { continue }
      let time = CMTimeSubtract(presentationTime, range.start).seconds
      guard time.isFinite, time >= 0, time < durationSeconds else { continue }
      if let lastSampleTime, time <= lastSampleTime { continue }

      lastSample = sample
      lastSampleTime = time

      if time + 0.000_001 >= nextSampleTime {
        try analyzeFrame(sample, time: time)
        nextSampleTime = (floor((time + 0.000_001) / interval) + 1) * interval
      }

      if time - lastProgressTime >= 0.5 {
        lastProgressTime = time
        let value = min(0.99, time / durationSeconds)
        if value > lastProgressValue {
          lastProgressValue = value
          await progress(value)
        }
      }
    }

    if reader.status == .failed {
      throw MovieError.cannotRead(reader.error?.localizedDescription ?? "Reader failed.")
    }
    try Task.checkCancellation()
    if let lastSample, let lastSampleTime, lastAnalyzedTime != lastSampleTime {
      try analyzeFrame(lastSample, time: lastSampleTime)
    }
    guard !frames.isEmpty else { throw MovieError.noFrames }

    let estimate: VisionEstimate
    switch setup.drill {
    case .sprint10, .sprint20, .mile, .coneSlalom, .weakFootSlalom:
      estimate = MotionAnalysis.measure(frames, setup: setup)
    case .juggling, .firstTouch, .longPass, .wallPassing, .targetShooting, .weakFootWallPassing:
      estimate = BallAnalysis.measure(frames, setup: setup)
    }
    await progress(1)
    return estimate
  }

  private nonisolated static func sampleInterval(for drill: DrillID) -> Double {
    switch drill {
    case .sprint10, .sprint20:
      1.0 / 24.0
    case .mile:
      0.2
    case .coneSlalom, .weakFootSlalom:
      1.0 / 12.0
    case .juggling, .firstTouch, .longPass, .wallPassing,
         .targetShooting, .weakFootWallPassing:
      1.0 / 15.0
    }
  }

  private nonisolated static func makeUprightBuffer(
    from sample: CMSampleBuffer,
    transform: CGAffineTransform,
    context: CIContext,
    colorSpace: CGColorSpace,
    reusableBuffer: inout CVPixelBuffer?
  ) throws -> CVPixelBuffer {
    guard let source = CMSampleBufferGetImageBuffer(sample) else {
      throw MovieError.invalidImage
    }
    // AVFoundation measures y down; Core Image measures it up. We rebase the extent below.
    let uprightTransform = CGAffineTransform(a: transform.a, b: -transform.b, c: -transform.c, d: transform.d, tx: 0, ty: 0)
    let transformed = CIImage(cvPixelBuffer: source).transformed(by: uprightTransform)
    let extent = transformed.extent.standardized.integral
    guard extent.width.isFinite, extent.height.isFinite,
          extent.width > 0, extent.height > 0 else {
      throw MovieError.invalidImage
    }

    let maximumDimension: CGFloat = 1600
    let scale = min(1, maximumDimension / max(extent.width, extent.height))
    let width = max(1, Int((extent.width * scale).rounded(.down)))
    let height = max(1, Int((extent.height * scale).rounded(.down)))
    if reusableBuffer == nil || CVPixelBufferGetWidth(reusableBuffer!) != width
      || CVPixelBufferGetHeight(reusableBuffer!) != height {
      var buffer: CVPixelBuffer?
      let attributes: [String: Any] = [
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        kCVPixelBufferIOSurfacePropertiesKey as String: [:]
      ]
      guard CVPixelBufferCreate(
        kCFAllocatorDefault,
        width,
        height,
        kCVPixelFormatType_32BGRA,
        attributes as CFDictionary,
        &buffer
      ) == kCVReturnSuccess, let buffer else {
        throw MovieError.invalidImage
      }
      reusableBuffer = buffer
    }
    guard let reusableBuffer else { throw MovieError.invalidImage }

    let upright = transformed.transformed(
      by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY)
    ).transformed(by: CGAffineTransform(scaleX: CGFloat(width) / extent.width,
                                        y: CGFloat(height) / extent.height))
    context.render(
      upright,
      to: reusableBuffer,
      bounds: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)),
      colorSpace: colorSpace
    )
    return reusableBuffer
  }

  private nonisolated static func poseSample(
    in pixelBuffer: CVPixelBuffer,
    at time: Double,
    request: VNDetectHumanBodyPoseRequest
  ) throws -> PoseSample {
    let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
    try handler.perform([request])
    let observations = request.results ?? []
    var frame = VisionFrame(
      time: time,
      hip: nil,
      leftAnkle: nil,
      rightAnkle: nil,
      leftKnee: nil,
      rightKnee: nil,
      ball: nil,
      ballRadius: nil,
      multiplePlayers: observations.count > 1
    )
    var playerRegions: [CGRect] = []
    playerRegions.reserveCapacity(observations.count)

    var firstPoints: [VNHumanBodyPoseObservation.JointName: VNRecognizedPoint]?
    for (index, observation) in observations.enumerated() {
      guard let points = try? observation.recognizedPoints(.all) else { continue }
      if index == 0 { firstPoints = points }
      if let region = playerRegion(points) { playerRegions.append(region) }
    }
    guard let points = firstPoints else {
      return PoseSample(frame: frame, playerRegions: playerRegions)
    }

    func point(_ joint: VNHumanBodyPoseObservation.JointName) -> FieldPoint? {
      guard let recognized = points[joint], recognized.confidence >= 0.2 else { return nil }
      return FieldPoint(Double(recognized.location.x), 1 - Double(recognized.location.y))
    }

    let leftHip = point(.leftHip)
    let rightHip = point(.rightHip)
    if let root = point(.root) {
      frame.hip = root
    } else if let leftHip, let rightHip {
      frame.hip = FieldPoint((leftHip.x + rightHip.x) / 2, (leftHip.y + rightHip.y) / 2)
    } else {
      frame.hip = leftHip ?? rightHip
    }
    frame.leftKnee = point(.leftKnee)
    frame.rightKnee = point(.rightKnee)
    frame.leftAnkle = point(.leftAnkle)
    frame.rightAnkle = point(.rightAnkle)
    return PoseSample(frame: frame, playerRegions: playerRegions)
  }

  private nonisolated static func playerRegion(
    _ points: [VNHumanBodyPoseObservation.JointName: VNRecognizedPoint]
  ) -> CGRect? {
    var minX = CGFloat.infinity
    var maxX = -CGFloat.infinity
    var minY = CGFloat.infinity
    var maxY = -CGFloat.infinity
    for point in points.values where point.confidence >= 0.1 {
      minX = min(minX, point.location.x)
      maxX = max(maxX, point.location.x)
      minY = min(minY, point.location.y)
      maxY = max(maxY, point.location.y)
    }
    guard minX.isFinite, maxX.isFinite, minY.isFinite, maxY.isFinite else { return nil }
    let bodyWidth = maxX - minX
    let bodyHeight = maxY - minY
    let width = min(1, max(0.12, bodyWidth * 1.8))
    let height = min(1, max(0.12, bodyHeight * 1.3))
    let rect = CGRect(
      x: (minX + maxX) / 2 - width / 2,
      y: 1 - maxY - bodyHeight * 0.05,
      width: width,
      height: height
    )
    return normalizedRegion(rect)
  }

  private nonisolated static func detectBall(
    using detector: BallDetector,
    in pixelBuffer: CVPixelBuffer,
    playerRegions: [CGRect],
    time: Double,
    track: BallTrack,
    sampleIndex: Int,
    fullScanStride: Int
  ) throws -> BallHit? {
    let trackedRegion = ballRegion(at: time, track: track)
    let useLocalFirst = trackedRegion != nil && sampleIndex % fullScanStride != 0
    if useLocalFirst, let trackedRegion,
       let hit = try validHit(detector.detect(in: pixelBuffer, region: trackedRegion)) {
      return hit
    }
    if let hit = try validHit(detector.detect(in: pixelBuffer, region: nil)) { return hit }
    if !useLocalFirst, let trackedRegion,
       let hit = try validHit(detector.detect(in: pixelBuffer, region: trackedRegion)) {
      return hit
    }
    for region in playerRegions {
      if let hit = try validHit(detector.detect(in: pixelBuffer, region: region)) { return hit }
    }
    return nil
  }

  private nonisolated static func validHit(_ hit: BallHit?) -> BallHit? {
    guard let hit, hit.center.x.isFinite, hit.center.y.isFinite,
          (0...1).contains(hit.center.x), (0...1).contains(hit.center.y),
          hit.radius.isFinite, hit.radius > 0, hit.radius <= 0.5 else { return nil }
    return hit
  }

  private nonisolated static func ballRegion(at time: Double, track: BallTrack) -> CGRect? {
    guard let latest = track.latest else { return nil }
    let elapsed = time - latest.time
    guard elapsed >= 0, elapsed <= 1 else { return nil }

    var velocityX = 0.0
    var velocityY = 0.0
    if let previous = track.previous {
      let delta = latest.time - previous.time
      if delta > 0.02, delta <= 1 {
        velocityX = (latest.center.x - previous.center.x) / delta
        velocityY = (latest.center.y - previous.center.y) / delta
      }
    }
    let predictionTime = min(elapsed, 0.25)
    let center = FieldPoint(
      min(1, max(0, latest.center.x + velocityX * predictionTime)),
      min(1, max(0, latest.center.y + velocityY * predictionTime))
    )
    let radius = max(0.005, latest.radius)
    let width = min(1, max(0.14, radius * 10 + abs(velocityX) * elapsed * 2))
    let height = min(1, max(0.14, radius * 10 + abs(velocityY) * elapsed * 2))
    return normalizedRegion(CGRect(
      x: CGFloat(center.x - width / 2),
      y: CGFloat(center.y - height / 2),
      width: CGFloat(width),
      height: CGFloat(height)
    ))
  }

  private nonisolated static func normalizedRegion(_ rect: CGRect) -> CGRect? {
    guard rect.minX.isFinite, rect.minY.isFinite,
          rect.width.isFinite, rect.height.isFinite,
          rect.width > 0, rect.height > 0 else { return nil }
    let x = min(1, max(0, rect.minX))
    let y = min(1, max(0, rect.minY))
    let maxX = min(1, max(x, rect.maxX))
    let maxY = min(1, max(y, rect.maxY))
    guard maxX - x >= 0.04, maxY - y >= 0.04 else { return nil }
    return CGRect(x: x, y: y, width: maxX - x, height: maxY - y)
  }
}
