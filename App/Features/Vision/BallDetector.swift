import Accelerate
import CoreML
import CoreVideo

// One instance per movie, used serially on the analysis task.
final class BallDetector {
  private let model: MLModel
  private let input: MLMultiArray
  private let features: MLDictionaryFeatureProvider
  private let side = 384
  private var pixels: vImage_Buffer

  init() throws {
    guard let url = Bundle.main.url(forResource: "RFDETRNano", withExtension: "mlmodelc") else {
      throw CocoaError(.fileNoSuchFile)
    }
    model = try MLModel(contentsOf: url)
    input = try MLMultiArray(shape: [1, 3, 384, 384], dataType: .float16)
    features = try MLDictionaryFeatureProvider(dictionary: ["image_input": input])
    pixels = try vImage_Buffer(width: side, height: side, bitsPerPixel: 32)
  }

  deinit { pixels.free() }

  func detect(in buffer: CVPixelBuffer, region: CGRect?) throws -> (center: FieldPoint, radius: Double)? {
    let rect = region ?? CGRect(x: 0, y: 0, width: 1, height: 1)
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    let x = Int(rect.minX * Double(width)), y = Int(rect.minY * Double(height))
    let w = min(width - x, Int(rect.width * Double(width)))
    let h = min(height - y, Int(rect.height * Double(height)))
    guard w > 0, h > 0 else { return nil }
    guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { throw CocoaError(.fileReadUnknown) }
    let status: vImage_Error
    do {
      defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
      guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw CocoaError(.fileReadUnknown) }
      let stride = CVPixelBufferGetBytesPerRow(buffer)
      var source = vImage_Buffer(data: base.advanced(by: y * stride + x * 4), height: UInt(h), width: UInt(w), rowBytes: stride)
      status = vImageScale_ARGB8888(&source, &pixels, nil, vImage_Flags(kvImageNoFlags))
    }
    guard status == kvImageNoError else { throw CocoaError(.fileReadCorruptFile) }

    // The model divides RGB by 255 and applies its own ImageNet normalization.
    let plane = side * side
    input.withUnsafeMutableBufferPointer(ofType: Float16.self) { values, _ in
      for row in 0..<side {
        let src = pixels.data.advanced(by: row * pixels.rowBytes).assumingMemoryBound(to: UInt8.self)
        for col in 0..<side {
          let i = row * side + col
          values[i] = Float16(src[col * 4 + 2])
          values[i + plane] = Float16(src[col * 4 + 1])
          values[i + plane * 2] = Float16(src[col * 4])
        }
      }
    }
    let output = try model.prediction(from: features)
    guard let labels = output.featureValue(for: "labels")?.multiArrayValue,
          let scores = output.featureValue(for: "scores")?.multiArrayValue,
          let boxes = output.featureValue(for: "boxes")?.multiArrayValue else { throw CocoaError(.fileReadCorruptFile) }
    // RF-DETR returns descending scores and normalized center/size boxes. COCO 37 is sports ball.
    for i in 0..<scores.count {
      if scores[i].doubleValue < 0.3 { break }
      guard labels[i].intValue == 37 else { continue }
      let center = FieldPoint((Double(x) + boxes[4 * i].doubleValue * Double(w)) / Double(width),
                              (Double(y) + boxes[4 * i + 1].doubleValue * Double(h)) / Double(height))
      let radius = (boxes[4 * i + 2].doubleValue * rect.width + boxes[4 * i + 3].doubleValue * rect.height) / 4
      return (center, radius)
    }
    return nil
  }
}
