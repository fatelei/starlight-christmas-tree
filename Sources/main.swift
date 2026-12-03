import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

private let lilac = Color(red: 0.86, green: 0.78, blue: 0.98)
private let ivory = Color(red: 0.98, green: 0.94, blue: 0.89)

private final class Studio: ObservableObject {
    let scene = TreeScene()
    let camera = Camera()
    let samples = bundledCards()
    @Published var selected: Int?
    @Published private(set) var imported: [CGImage] = []
    @Published private(set) var scattered = false
    @Published var notice: String?
    enum RecordingState { case idle, recording, finishing, ready }
    @Published private(set) var recordingState: RecordingState = .idle
    @Published private(set) var recordingSeconds = 0
    private var recorder: MovieRecorder?
    private var recordingTimer: Timer?
    private var recordingStarted: Double = 0
    private let started = ProcessInfo.processInfo.systemUptime
    private var spreadFrom: CGFloat = 0.90
    private var spreadChanged: Double = 0.20
    private var angleFrom: CGFloat = 0.29
    private var angleTarget: CGFloat = 0.29
    private var angleChanged: Double = 0
    private var previousHand: CGFloat?
    private var dragStart: CGFloat?
    private var gate = GestureGate()
    private var spotlightSlot = 0

    var photos: [CGImage] { imported.isEmpty ? samples : imported }
    private var time: Double { ProcessInfo.processInfo.systemUptime - started }

    init() {
        camera.onHand = { [weak self] hand in self?.onHand(hand) }
    }

    func frame() -> TreeFrame {
        let now = time
        let t = min(1, max(0, (now - spreadChanged) / (scattered ? 0.92 : 1.42)))
        let eased = t * t * (3 - 2 * t)
        return TreeFrame(time: now, angle: angle(at: now) + 0.075 * sin(now * 0.38),
                         spread: spreadFrom + ((scattered ? 1 : 0) - spreadFrom) * eased)
    }

    func setScattered(_ value: Bool) {
        guard value != scattered else { return }
        spreadFrom = frame().spread
        spreadChanged = time
        scattered = value
    }

    private func angle(at now: Double) -> CGFloat {
        let t = 1 - exp(-max(0, now - angleChanged) * 13)
        return angleFrom + (angleTarget - angleFrom) * t
    }

    private func rotate(to target: CGFloat) {
        let now = time
        angleFrom = angle(at: now)
        angleChanged = now
        angleTarget = target
    }

    func drag(_ translation: CGFloat) {
        if dragStart == nil { dragStart = angleTarget }
        rotate(to: (dragStart ?? angleTarget) + translation * 0.008)
    }

    func endDrag() { dragStart = nil }

    private func onHand(_ signal: HandSignal) {
        if gate.consume(signal) {
            switch signal {
            case .open: if selected == nil { setScattered(true) }
            case .fist: if selected == nil { setScattered(false) }
            case .pinch:
                if selected != nil { selected = nil }
                else {
                    selected = spotlightSlot
                    spotlightSlot = (spotlightSlot + 1) % max(1, photos.count)
                }
            default: break
            }
        }
        switch signal {
        case let .open(x), let .neutral(x):
            if let previousHand, abs(x - previousHand) < 0.15, selected == nil {
                let delta = x - previousHand
                if abs(delta) > 0.003 { rotate(to: angleTarget + delta * 9) }
            }
            previousHand = x
        default: previousHand = nil
        }
    }

    func loadPhotos() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = "选择要挂在圣诞树上的照片。最多 33 张。"
        guard panel.runModal() == .OK else { return }
        let fileCount = panel.urls.count
        let urls = Array(panel.urls.prefix(33))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1500
            ]
            let images = urls.compactMap { url -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if images.isEmpty {
                    self.notice = "没有读到可用的照片。"
                    return
                }
                self.selected = nil
                self.spotlightSlot = 0
                self.imported = images
                if images.count < urls.count || fileCount > 33 {
                    self.notice = "已导入 \(images.count) 张照片。"
                }
            }
        }
    }

    func recordingAction() {
        switch recordingState {
        case .idle: startRecording()
        case .recording: stopRecording()
        case .ready: saveRecording()
        case .finishing: break
        }
    }

    private func startRecording() {
        do {
            recorder = try MovieRecorder()
            recordingSeconds = 0
            recordingStarted = time
            recordingState = .recording
            captureFrame()
            let timer = Timer(timeInterval: 1 / Double(MovieRecorder.framesPerSecond), repeats: true) { [weak self] _ in
                self?.captureFrame()
            }
            RunLoop.main.add(timer, forMode: .common)
            recordingTimer = timer
        } catch {
            notice = "无法开始录制，请重试。"
        }
    }

    private func captureFrame() {
        guard recordingState == .recording, let recorder else { return }
        let elapsed = time - recordingStarted
        let wholeSeconds = Int(elapsed)
        if recordingSeconds != wholeSeconds { recordingSeconds = wholeSeconds }
        let currentPhotos = photos
        let shownPhoto = selected.flatMap { index in
            currentPhotos.isEmpty ? nil : currentPhotos[index % currentPhotos.count]
        }
        recorder.capture(at: elapsed, scene: scene, frame: frame(), photos: currentPhotos, spotlight: shownPhoto)
    }

    private func stopRecording() {
        guard let recorder else { return }
        recordingTimer?.invalidate()
        recordingTimer = nil
        recordingState = .finishing
        recorder.finish(at: time - recordingStarted) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.recordingState = .ready
                self.saveRecording()
            case .failure:
                self.discardRecording()
                self.notice = "没能生成视频，请重新录制。"
            }
        }
    }

    private func saveRecording() {
        guard let recorder, recordingState == .ready else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "星灯圣诞树.mp4"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            let data = try Data(contentsOf: recorder.url, options: .mappedIfSafe)
            try data.write(to: destination, options: .atomic)
            discardRecording()
        } catch {
            notice = "未能保存视频，可以换个位置再保存。"
        }
    }

    func discardRecording() {
        recorder = nil
        recordingState = .idle
    }

    deinit { recordingTimer?.invalidate() }
}

private struct StudioView: View {
    @StateObject private var studio = Studio()
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 53

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 890
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                    let frame = studio.frame()
                    let photos = studio.photos
                    Canvas(opaque: true) { context, size in
                        context.withCGContext { studio.scene.draw($0, size, frame, photos: photos) }
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 7).onChanged { studio.drag($0.translation.width) }
                    .onEnded { _ in studio.endDrag() })
                .onTapGesture(coordinateSpace: .local) { point in
                    let cards = studio.scene.photoPlacements(proxy.size, studio.frame())
                    if let hit = cards.reversed().first(where: { $0.contains(point) }) {
                        studio.selected = hit.slot
                    }
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 13) {
                        Image(systemName: "sparkle").font(.system(size: 21, weight: .regular)).foregroundStyle(lilac)
                        Text("星灯圣诞树").font(.system(size: 17, weight: .semibold)).tracking(3).foregroundStyle(ivory)
                        Spacer()
                        CameraButton(camera: studio.camera)
                    }
                    Spacer()
                    if !compact {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("圣诞夜").font(.system(size: titleSize, weight: .regular, design: .serif)).foregroundStyle(ivory)
                            Text("把回忆挂上星光。").font(.system(size: 14)).tracking(1.4).foregroundStyle(lilac)
                        }
                        .allowsHitTesting(false)
                        .padding(.bottom, 26)
                    }
                    Spacer()
                    if !compact { guide.padding(.bottom, 61) }
                }
                .padding(.horizontal, 31).padding(.top, 23)

                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        Spacer()
                        CameraInset(camera: studio.camera)
                    }.padding(.trailing, 30)
                }.padding(.bottom, 95)

                VStack(spacing: 9) {
                    Spacer()
                    HStack(spacing: 6) {
                        StudioButton("聚合", icon: "sparkle", accented: !studio.scattered) { studio.setScattered(false) }
                            .keyboardShortcut("1", modifiers: [])
                        StudioButton("散开", icon: "sparkles", accented: studio.scattered) { studio.setScattered(true) }
                            .keyboardShortcut("2", modifiers: [])
                        Rectangle().fill(.white.opacity(0.14)).frame(width: 1, height: 20).padding(.horizontal, 3)
                        StudioButton(studio.imported.isEmpty ? "添加照片" : "\(studio.imported.count) 张照片", icon: "photo.on.rectangle") { studio.loadPhotos() }
                        recordingButton
                    }
                    .padding(6)
                    .background(.black.opacity(0.66), in: Capsule())
                    .overlay { Capsule().strokeBorder(.white.opacity(0.15)) }
                    if compact {
                        Text("张掌散开 · 握拳聚合 · 横移旋转 · 捏合看照片")
                            .font(.system(size: 11)).foregroundStyle(ivory.opacity(0.80))
                    } else {
                        Text("拖动旋转 · 点按照片放大")
                            .font(.system(size: 11)).foregroundStyle(ivory.opacity(0.66))
                    }
                }.padding(.bottom, 19)

                if let selected = studio.selected, !studio.photos.isEmpty {
                    spotlight(studio.photos[selected % studio.photos.count], available: proxy.size)
                }
            }
        }
        .frame(minWidth: 720, minHeight: 530)
        .background(Color(red: 0.025, green: 0.024, blue: 0.067))
        .preferredColorScheme(.dark)
        .alert("星灯圣诞树", isPresented: Binding(get: { studio.notice != nil }, set: { if !$0 { studio.notice = nil } })) {
            Button("好", role: .cancel) { studio.notice = nil }
        } message: { Text(studio.notice ?? "") }
        .onDisappear { studio.camera.stop() }
    }

    @ViewBuilder
    private var recordingButton: some View {
        switch studio.recordingState {
        case .idle:
            StudioButton("录制视频", icon: "record.circle") { studio.recordingAction() }
        case .recording:
            let minutes = studio.recordingSeconds / 60
            let seconds = studio.recordingSeconds % 60
            let duration = String(format: "%02d:%02d", minutes, seconds)
            StudioButton("停止录制  " + duration, icon: "stop.circle.fill", accented: true) { studio.recordingAction() }
        case .finishing:
            StudioButton("正在生成视频…", icon: "hourglass") {}.disabled(true)
        case .ready:
            StudioButton("保存视频", icon: "square.and.arrow.down") { studio.recordingAction() }
                .contextMenu { Button("丢弃录制", role: .destructive) { studio.discardRecording() } }
        }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("张掌散开", systemImage: "hand.raised")
            Label("握拳聚合", systemImage: "hand.raised.slash")
            Label("横移旋转", systemImage: "arrow.left.and.right")
            Label("捏合看照片", systemImage: "hand.pinch")
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(ivory.opacity(0.75))
        .padding(13)
        .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 11))
        .allowsHitTesting(false)
    }

    private func spotlight(_ photo: CGImage, available: CGSize) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.75).onTapGesture { studio.selected = nil }
            VStack {
                Spacer()
                Image(decorative: photo, scale: 1)
                    .resizable().scaledToFit()
                    .frame(maxWidth: min(available.width * 0.72, 690), maxHeight: available.height * 0.73)
                    .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 30)
                    .background(ivory)
                    .shadow(color: lilac.opacity(0.35), radius: 35)
                    .accessibilityLabel("放大的照片")
                Spacer()
            }.frame(maxWidth: .infinity)
            VStack(alignment: .trailing, spacing: 8) {
                StudioButton("关闭照片", icon: "xmark", accented: true) { studio.selected = nil }
                    .keyboardShortcut(.cancelAction)
                if studio.recordingState == .recording { recordingButton }
            }
            .padding(23)
        }
    }
}

private struct StudioButton: View {
    let text: String
    let icon: String
    var accented = false
    let action: () -> Void

    init(_ text: String, icon: String, accented: Bool = false, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.accented = accented
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(text, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14).frame(height: 37)
                .foregroundStyle(accented ? Color(red: 0.12, green: 0.08, blue: 0.20) : ivory)
                .background(accented ? lilac : .white.opacity(0.065), in: Capsule())
                .overlay { Capsule().strokeBorder(.white.opacity(accented ? 0.20 : 0.09)) }
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
}

private struct CameraButton: View {
    @ObservedObject var camera: Camera

    var body: some View {
        let on = camera.state == .running || camera.state == .starting
        StudioButton(on ? "关闭摄像头" : "开启摄像头", icon: on ? "video.fill" : "video", accented: !on) {
            if on { camera.stop() } else { camera.start() }
        }
    }
}

private struct CameraInset: View {
    @ObservedObject var camera: Camera

    var body: some View {
        switch camera.state {
        case .off:
            EmptyView()
        case .starting:
            status("正在启动摄像头…")
        case let .issue(message):
            status(message)
        case .running:
            VStack(alignment: .leading, spacing: 8) {
                CameraPreview(session: camera.session)
                    .frame(width: 155, height: 103)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                Text(handStatus).font(.system(size: 12, weight: .medium)).foregroundStyle(ivory)
            }
            .padding(8)
            .background(Color(red: 0.11, green: 0.085, blue: 0.17).opacity(0.95), in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(lilac.opacity(0.22)) }
        }
    }

    private func status(_ message: String) -> some View {
        Text(message).font(.system(size: 12)).foregroundStyle(ivory)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 186, alignment: .leading)
            .padding(11)
            .background(Color(red: 0.14, green: 0.10, blue: 0.20), in: RoundedRectangle(cornerRadius: 10))
    }

    private var handStatus: String {
        switch camera.hand {
        case .absent: "请将一只手放入画面"
        case .neutral: "已识别手掌"
        case .open: "张掌 · 散开"
        case .fist: "握拳 · 聚合"
        case .pinch: "捏合 · 查看照片"
        }
    }
}

private struct NoelApp: App {
    var body: some Scene {
        WindowGroup("星灯圣诞树", id: "studio") { StudioView() }
            .defaultSize(width: 1080, height: 720)
            .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--render-previews" {
    let directory = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    let scene = TreeScene(), photos = bundledCards()
    for (name, spread) in [("聚合", 0.0), ("散开", 1.0)] {
        let frame = TreeFrame(time: 2.1, angle: 0.33, spread: spread)
        guard let png = scene.png(CGSize(width: 1280, height: 900), frame, photos: photos) else { exit(1) }
        try png.write(to: directory.appendingPathComponent(name + ".png"))
    }
    var gate = GestureGate()
    precondition(!gate.consume(.open(0.5)))
    precondition(!gate.consume(.open(0.5)))
    precondition(gate.consume(.open(0.5)))
    precondition(!gate.consume(.open(0.5)))
    precondition(!gate.consume(.fist))
    precondition(!gate.consume(.fist))
    precondition(gate.consume(.fist))
    precondition(!gate.consume(.pinch))
    precondition(!gate.consume(.pinch))
    precondition(gate.consume(.pinch))
} else {
    NoelApp.main()
}
