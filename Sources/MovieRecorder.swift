import AVFoundation
import CoreGraphics

final class MovieRecorder {
    static let framesPerSecond = 30
    private static let width = 1280
    private static let height = 720

    enum Failure: Error { case configuration, encoding, empty }

    let url: URL
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let queue = DispatchQueue(label: "noel.movie", qos: .userInitiated)
    private let frameSlot = DispatchSemaphore(value: 1)
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var lastFrame: CMTime?
    private var failed = false

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Self.width,
            AVVideoHeightKey: Self.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 9_000_000,
                AVVideoExpectedSourceFrameRateKey: Self.framesPerSecond
            ]
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Self.width,
            kCVPixelBufferHeightKey as String: Self.height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw Failure.configuration }
        writer.add(input)
        guard writer.startWriting() else {
            try? FileManager.default.removeItem(at: url)
            throw writer.error ?? Failure.encoding
        }
        writer.startSession(atSourceTime: .zero)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func capture(at seconds: Double, scene: TreeScene, frame: TreeFrame, photos: [CGImage], spotlight: CGImage?) {
        // Keep at most one render in flight. The timestamps preserve real time if a frame is skipped.
        guard frameSlot.wait(timeout: .now()) == .success else { return }
        queue.async { [self] in
            defer { frameSlot.signal() }
            guard !failed, writer.status == .writing, input.isReadyForMoreMediaData else { return }
            guard let pool = adaptor.pixelBufferPool else { failed = true; return }
            var pixelBuffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer) == kCVReturnSuccess,
                  let buffer = pixelBuffer, draw(buffer, scene: scene, frame: frame, photos: photos, spotlight: spotlight) else {
                failed = true
                return
            }
            let timestamp: CMTime = lastFrame == nil ? .zero : CMTime(seconds: seconds, preferredTimescale: 60_000)
            if let lastFrame, timestamp <= lastFrame { return }
            guard adaptor.append(buffer, withPresentationTime: timestamp) else { failed = true; return }
            lastFrame = timestamp
        }
    }

    func finish(at seconds: Double, completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async { [self] in
            guard !failed, writer.status == .writing, let lastFrame else {
                let error = writer.error ?? (failed ? Failure.encoding : Failure.empty)
                if writer.status == .writing { writer.cancelWriting() }
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            let minimumEnd = lastFrame + CMTime(value: 1, timescale: Int32(Self.framesPerSecond))
            let duration = CMTime(seconds: seconds, preferredTimescale: 60_000)
            writer.endSession(atSourceTime: max(minimumEnd, duration))
            input.markAsFinished()
            writer.finishWriting { [self] in
                let result: Result<URL, Error> = writer.status == .completed
                    ? .success(url) : .failure(writer.error ?? Failure.encoding)
                DispatchQueue.main.async { completion(result) }
            }
        }
    }

    private func draw(_ buffer: CVPixelBuffer, scene: TreeScene, frame: TreeFrame, photos: [CGImage], spotlight: CGImage?) -> Bool {
        guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let width = Self.width, height = Self.height
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let pixels = CVPixelBufferGetBaseAddress(buffer),
              let context = CGContext(data: pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: colorSpace, bitmapInfo: info) else {
            return false
        }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let size = CGSize(width: width, height: height)
        scene.draw(context, size, frame, photos: photos)
        if let spotlight { scene.drawSpotlight(context, size, photo: spotlight) }
        context.flush()
        return true
    }
}
