import AppKit
import AVFoundation
import SwiftUI
import Vision

enum HandSignal: Equatable {
    case absent, neutral(CGFloat), open(CGFloat), fist, pinch
}

struct GestureGate {
    private var candidate = 0
    private var count = 0
    private var delivered = 0

    mutating func consume(_ hand: HandSignal) -> Bool {
        let kind: Int
        switch hand {
        case .absent, .neutral: kind = 0
        case .open: kind = 1
        case .pinch: kind = 2
        case .fist: kind = 3
        }
        if candidate == kind {
            count += 1
        } else {
            candidate = kind
            count = 1
        }
        guard count >= 3, delivered != kind else { return false }
        delivered = kind
        return kind != 0
    }

}

final class Camera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum State: Equatable {
        case off, starting, running, issue(String)
    }

    @Published private(set) var state: State = .off
    @Published private(set) var hand: HandSignal = .absent
    var onHand: ((HandSignal) -> Void)?
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "noel.camera.session")
    private let analysisQueue = DispatchQueue(label: "noel.camera.vision", qos: .userInitiated)
    private let request = VNDetectHumanHandPoseRequest()
    private var lastFrame = -Double.infinity
    private var wantsCamera = false
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        request.maximumHandCount = 1
        let center = NotificationCenter.default
        observers = [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification].map { notification in
            center.addObserver(forName: notification, object: session, queue: .main) { [weak self] _ in
                guard let self, self.wantsCamera else { return }
                self.stop()
                self.state = .issue("镜头连接中断，请重新开启。")
            }
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func start() {
        guard !wantsCamera else { return }
        wantsCamera = true
        state = .starting
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: enableCapture()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] allowed in
                DispatchQueue.main.async {
                    guard let self, self.wantsCamera else { return }
                    if allowed { self.enableCapture() } else { self.permissionError() }
                }
            }
        default: permissionError()
        }
    }

    func stop() {
        wantsCamera = false
        state = .off
        hand = .absent
        onHand?(.absent)
        sessionQueue.async { [self] in if session.isRunning { session.stopRunning() } }
    }

    private func permissionError() {
        wantsCamera = false
        state = .issue("请在系统设置的「隐私与安全性 → 摄像头」中授权。")
    }

    private func enableCapture() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                if session.inputs.isEmpty { try configure() }
                session.startRunning()
                let active = session.isRunning
                DispatchQueue.main.async {
                    guard self.wantsCamera else { return }
                    self.state = active ? .running : .issue("镜头未能启动，请重新开启。")
                    self.wantsCamera = active
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.wantsCamera else { return }
                    self.wantsCamera = false
                    self.state = .issue("找不到可用镜头，请检查连接后重试。")
                }
            }
        }
    }

    private func configure() throws {
        enum ConfigurationError: Error { case unavailable }
        guard let device = AVCaptureDevice.default(for: .video) else { throw ConfigurationError.unavailable }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: analysisQueue)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        guard session.canAddInput(input) else { throw ConfigurationError.unavailable }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            throw ConfigurationError.unavailable
        }
        session.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFrame > 0.055 else { return }
        lastFrame = now
        let signal: HandSignal
        do {
            try VNImageRequestHandler(cmSampleBuffer: sample, orientation: .up).perform([request])
            signal = try request.results?.first.map(Self.classify) ?? .absent
        } catch {
            signal = .absent
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.state == .running else { return }
            self.onHand?(signal)
            let labelSignal: HandSignal
            switch signal {
            case .open: labelSignal = .open(0)
            case .neutral: labelSignal = .neutral(0)
            default: labelSignal = signal
            }
            if self.hand != labelSignal { self.hand = labelSignal }
        }
    }

    private static func classify(_ detection: VNHumanHandPoseObservation) throws -> HandSignal {
        let landmarks = try detection.recognizedPoints(.all)
        func point(_ joint: VNHumanHandPoseObservation.JointName) -> CGPoint? {
            guard let point = landmarks[joint], point.confidence >= 0.38 else { return nil }
            return point.location
        }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        guard let wrist = point(.wrist), let palm = point(.middleMCP), let indexBase = point(.indexMCP),
              let littleBase = point(.littleMCP) else { return .absent }
        let x = 1 - palm.x
        let span = max(distance(wrist, palm), distance(indexBase, littleBase))
        guard span > 0.035 else { return .neutral(x) }
        let fingers: [(VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName)] = [
            (.indexMCP, .indexPIP, .indexTip), (.middleMCP, .middlePIP, .middleTip),
            (.ringMCP, .ringPIP, .ringTip), (.littleMCP, .littlePIP, .littleTip)
        ]
        let shapes = fingers.compactMap { base, mid, tip -> (extended: Bool, folded: Bool)? in
            guard let a = point(base), let b = point(mid), let c = point(tip) else { return nil }
            let straightness = distance(a, c) / max(0.001, distance(a, b) + distance(b, c))
            return (straightness > 0.86 && distance(wrist, c) > distance(wrist, b) + 0.08 * span,
                    straightness < 0.72 || distance(wrist, c) < distance(wrist, b) - 0.045 * span)
        }
        if shapes.filter(\.folded).count >= 3 { return .fist }
        if let thumb = point(.thumbTip), let index = point(.indexTip),
           distance(thumb, index) < span * 0.32, shapes.contains(where: \.extended) { return .pinch }
        if shapes.filter(\.extended).count >= 3 && shapes.filter(\.folded).isEmpty { return .open(x) }
        return .neutral(x)
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> CaptureView { CaptureView(session: session) }
    func updateNSView(_ nsView: CaptureView, context: Context) {
        guard let connection = nsView.preview.connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = true
    }
}

final class CaptureView: NSView {
    let preview: AVCaptureVideoPreviewLayer
    init(session: AVCaptureSession) {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        wantsLayer = true
        preview.videoGravity = .resizeAspectFill
        layer?.addSublayer(preview)
    }
    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.frame = bounds
        CATransaction.commit()
    }
}
