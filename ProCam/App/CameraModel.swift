import AVFoundation
import SwiftUI
import UIKit

/// マニュアル操作で選べる項目
enum ManualControl: String, CaseIterable, Identifiable {
    case exposure, iso, shutter, whiteBalance, focus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: "露出"
        case .iso: "ISO"
        case .shutter: "SS"
        case .whiteBalance: "WB"
        case .focus: "ピント"
        }
    }
}

/// 撮影モード
enum ShootingMode: String, CaseIterable, Identifiable {
    case auto, manual, multiLens

    var id: String { rawValue }
}

struct FocusMarker: Equatable {
    let point: CGPoint
    let id = UUID()
}

/// 画面の状態をまとめ、CameraService に指示を出す
@MainActor
final class CameraModel: ObservableObject {
    enum AuthState { case unknown, authorized, denied, unavailable }

    let service = CameraService()

    @Published private(set) var authState: AuthState = .unknown
    @Published private(set) var lenses: [LensOption] = []
    @Published private(set) var currentLensID: String?
    @Published private(set) var position: AVCaptureDevice.Position = .back
    @Published private(set) var capabilities = DeviceCapabilities()

    // 保存形式と表示の設定（次回起動時も残す）
    @Published var captureFormat: CaptureFormat {
        didSet { defaults.set(captureFormat.rawValue, forKey: "captureFormat") }
    }
    @Published var preferProRAW: Bool {
        didSet { defaults.set(preferProRAW, forKey: "preferProRAW") }
    }
    @Published var showGrid: Bool {
        didSet { defaults.set(showGrid, forKey: "showGrid") }
    }
    @Published var showLevel: Bool {
        didSet { defaults.set(showLevel, forKey: "showLevel") }
    }
    @Published var showHistogram: Bool {
        didSet { defaults.set(showHistogram, forKey: "showHistogram"); updateAnalysis() }
    }
    @Published var showPeaking: Bool {
        didSet { defaults.set(showPeaking, forKey: "showPeaking"); updateAnalysis() }
    }

    // 撮影モード
    @Published private(set) var mode: ShootingMode = .auto
    /// 同時撮影できるレンズの数（0 ならこの iPhone では使えない）
    @Published private(set) var multiLensCount = 0
    /// いま複数レンズを束ねたカメラにつながっているか
    @Published private(set) var isMultiLensConnected = false
    var isProMode: Bool { mode == .manual }
    @Published var selectedControl: ManualControl?
    @Published private(set) var manual = ManualSettings()
    @Published private(set) var readout = ExposureReadout()

    // 表示
    @Published private(set) var histogram: Histogram?
    @Published private(set) var peakingImage: CGImage?
    @Published private(set) var lastThumbnail: UIImage?
    @Published private(set) var shutterBlink = false
    @Published private(set) var focusMarker: FocusMarker?
    @Published private(set) var toast: String?
    @Published private(set) var capturesInFlight = 0

    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var currentDevice: AVCaptureDevice?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var toastTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    init() {
        captureFormat = CaptureFormat(rawValue: defaults.string(forKey: "captureFormat") ?? "") ?? .heif
        preferProRAW = defaults.object(forKey: "preferProRAW") as? Bool ?? true
        showGrid = defaults.object(forKey: "showGrid") as? Bool ?? false
        showLevel = defaults.object(forKey: "showLevel") as? Bool ?? true
        showHistogram = defaults.object(forKey: "showHistogram") as? Bool ?? false
        showPeaking = defaults.object(forKey: "showPeaking") as? Bool ?? false
    }

    // MARK: - 起動

    func start() async {
        guard authState == .unknown else { return }
        // シミュレーターなどカメラのない環境
        guard AVCaptureDevice.default(for: .video) != nil else {
            authState = .unavailable
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                authState = .denied
                return
            }
        default:
            authState = .denied
            return
        }

        service.onDeviceChanged = { [weak self] state in
            Task { @MainActor in self?.apply(state) }
        }
        service.onReadout = { [weak self] readout in
            Task { @MainActor in
                guard let self, self.isProMode, self.readout != readout else { return }
                self.readout = readout
            }
        }
        service.onAnalysis = { [weak self] analysis in
            Task { @MainActor in self?.apply(analysis) }
        }
        service.onFailure = { [weak self] message in
            Task { @MainActor in self?.showToast(message) }
        }
        multiLensCount = CameraService.multiLensDevice()?.constituentDevices.count ?? 0
        authState = .authorized
        updateAnalysis()
        service.start()
    }

    func resume() {
        guard authState == .authorized else { return }
        service.start()
    }

    func pause() {
        guard authState == .authorized else { return }
        service.stop()
    }

    func attach(previewLayer: AVCaptureVideoPreviewLayer) {
        self.previewLayer = previewLayer
        setUpRotation()
    }

    private func apply(_ state: DeviceState) {
        currentDevice = state.device
        position = state.position
        lenses = state.lenses
        currentLensID = state.device.uniqueID
        capabilities = state.capabilities
        isMultiLensConnected = state.isMultiLens
        if mode == .multiLens, state.isMultiLens, !state.supportsMultiLensCapture {
            showToast("この設定では同時撮影できないため、1 枚ずつの撮影になります")
        }

        // このカメラで使えない手動設定は自動に戻す
        var fixed = manual
        if !state.capabilities.supportsManualFocus { fixed.lensPosition = nil }
        if !state.capabilities.supportsManualWhiteBalance { fixed.temperature = nil }
        if !state.capabilities.supportsManualExposure { fixed.iso = nil; fixed.shutter = nil }
        if fixed != manual { updateManual(fixed) }

        setUpRotation()
    }

    private func apply(_ analysis: FrameAnalysis) {
        histogram = showHistogram && isProMode ? analysis.histogram : nil
        peakingImage = showPeaking && isProMode ? analysis.peaking : nil
    }

    private func updateAnalysis() {
        let histogramOn = isProMode && showHistogram
        let peakingOn = isProMode && showPeaking
        service.setAnalysisOptions(histogram: histogramOn, peaking: peakingOn)
        if !histogramOn { histogram = nil }
        if !peakingOn { peakingImage = nil }
    }

    /// 端末の向きに合わせて、プレビューと写真の回転を決める
    private func setUpRotation() {
        guard let device = currentDevice, let layer = previewLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview,
                                                  options: [.initial, .new]) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor in self?.setPreviewRotation(angle) }
        }
    }

    private func setPreviewRotation(_ angle: CGFloat) {
        guard let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    // MARK: - 操作

    func capture() {
        guard authState == .authorized else { return }
        if captureFormat.needsRAW && !capabilities.supportsAnyRAW {
            showToast("このカメラでは RAW を使えないため HEIF で保存します")
        }
        let angle = rotationCoordinator?.videoRotationAngleForHorizonLevelCapture ?? 90
        capturesInFlight += 1
        service.capture(
            format: captureFormat,
            preferProRAW: preferProRAW,
            rotationAngle: angle,
            onWillCapture: { [weak self] in
                Task { @MainActor in self?.blink() }
            },
            completion: { [weak self] result in
                Task { @MainActor in self?.finishCapture(result) }
            }
        )
    }

    private func blink() {
        shutterBlink = true
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            shutterBlink = false
        }
    }

    private func finishCapture(_ result: CaptureResult) {
        capturesInFlight = max(0, capturesInFlight - 1)
        if let thumbnail = result.thumbnail { lastThumbnail = thumbnail }
        if let message = result.errorMessage {
            showToast(message)
        } else if let note = result.note {
            showToast(note)
        } else if result.savedCount > 1 {
            showToast("\(result.savedCount) 枚を保存しました")
        }
    }

    func setMode(_ new: ShootingMode) {
        guard new != mode else { return }
        let old = mode
        mode = new
        if new != .manual {
            selectedControl = nil
            if !manual.isAllAuto { updateManual(ManualSettings()) }
        }
        if (old == .multiLens) != (new == .multiLens) {
            service.setMultiLensMode(new == .multiLens)
        }
        updateAnalysis()
    }

    var multiLensTitle: String { multiLensCount >= 3 ? "3レンズ" : "2レンズ" }

    func selectLens(_ lens: LensOption) {
        service.selectLens(id: lens.id)
    }

    func flipCamera() {
        service.flipCamera()
    }

    /// プレビュー上の点をタップしたとき（point はプレビューの座標）
    func tapPreview(at point: CGPoint) {
        guard let layer = previewLayer else { return }
        let devicePoint = layer.captureDevicePointConverted(fromLayerPoint: point)
        service.focus(at: devicePoint)
        focusMarker = FocusMarker(point: point)
    }

    func openPhotos() {
        if let url = URL(string: "photos-redirect://") {
            UIApplication.shared.open(url)
        }
    }

    // MARK: - マニュアル値

    private func updateManual(_ new: ManualSettings) {
        manual = new
        service.setManual(new)
    }

    var isoStops: [Float] { ExposureScale.isoStops(in: capabilities) }
    var shutterStops: [Double] { ExposureScale.shutterStops(in: capabilities) }

    var currentISO: Float { manual.iso ?? readout.iso }
    var currentShutter: Double { manual.shutter ?? readout.shutter }
    var currentTemperature: Float { manual.temperature ?? readout.temperature }
    var currentLensPosition: Float { manual.lensPosition ?? readout.lensPosition }

    func setBias(_ value: Float) {
        var m = manual
        m.bias = value
        updateManual(m)
    }

    /// ISO と SS は連動させない（一眼レフの M モードと同じ）。
    /// どちらかを手動にしたら、もう一方もいまの値（近い段階に丸める）で固定し、
    /// 自動に戻すときは両方そろえて戻す。
    func setISO(_ value: Float?) {
        var m = manual
        m.iso = value
        if value == nil {
            m.shutter = nil
        } else if m.shutter == nil {
            m.shutter = shutterStops[ExposureScale.nearestIndex(of: readout.shutter, in: shutterStops)]
        }
        updateManual(m)
    }

    func setShutter(_ value: Double?) {
        var m = manual
        m.shutter = value
        if value == nil {
            m.iso = nil
        } else if m.iso == nil {
            m.iso = isoStops[ExposureScale.nearestIndex(of: readout.iso, in: isoStops)]
        }
        updateManual(m)
    }

    func setTemperature(_ value: Float?) {
        var m = manual
        m.temperature = value
        updateManual(m)
    }

    func setLensPosition(_ value: Float?) {
        var m = manual
        m.lensPosition = value
        updateManual(m)
    }

    func isManual(_ control: ManualControl) -> Bool {
        switch control {
        case .exposure: manual.bias != 0
        case .iso: manual.iso != nil
        case .shutter: manual.shutter != nil
        case .whiteBalance: manual.temperature != nil
        case .focus: manual.lensPosition != nil
        }
    }

    func isAvailable(_ control: ManualControl) -> Bool {
        switch control {
        case .exposure: true
        case .iso, .shutter: capabilities.supportsManualExposure
        case .whiteBalance: capabilities.supportsManualWhiteBalance
        case .focus: capabilities.supportsManualFocus
        }
    }

    func resetToAuto(_ control: ManualControl) {
        switch control {
        case .exposure: setBias(0)
        case .iso: setISO(nil)
        case .shutter: setShutter(nil)
        case .whiteBalance: setTemperature(nil)
        case .focus: setLensPosition(nil)
        }
    }

    func valueText(for control: ManualControl) -> String {
        switch control {
        case .exposure:
            // ISO とシャッターを両方固定しているときは露出計を表示する
            let value = manual.isFullManualExposure ? readout.meterOffset : manual.bias
            return abs(value) < 0.05 ? "±0.0" : String(format: "%+.1f", value)
        case .iso:
            return currentISO > 0 ? "\(Int(currentISO.rounded()))" : "--"
        case .shutter:
            return ExposureScale.shutterLabel(currentShutter)
        case .whiteBalance:
            return "\(Int((currentTemperature / 50).rounded() * 50))K"
        case .focus:
            return manual.lensPosition == nil ? "AF" : String(format: "%.2f", currentLensPosition)
        }
    }

    // MARK: - お知らせ

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }
}
