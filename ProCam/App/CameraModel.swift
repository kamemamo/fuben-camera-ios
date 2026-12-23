import AVFoundation
import SwiftUI
import UIKit

/// マニュアル操作で選べる項目
enum ManualControl: String, CaseIterable, Identifiable {
    case iso, shutter, whiteBalance, tint, focus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iso: "ISO"
        case .shutter: "SS"
        case .whiteBalance: "WB"
        case .tint: String(localized: "ティント")
        case .focus: String(localized: "ピント")
        }
    }

    /// 色を決める項目か（選んでいるとき、タップした所をグレーと比べる）
    var isColor: Bool { self == .whiteBalance || self == .tint }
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

    /// ピントの合わせ方（タップで合わせるか、像のずれを見て自分で合わせるか）
    @Published var focusAid: FocusAid {
        didSet {
            defaults.set(focusAid.rawValue, forKey: "focusAid")
            resetFocusAid()
        }
    }

    /// 画像処理を最小にする（HDR 合成などをしない）
    @Published var minimalProcessing: Bool {
        didSet {
            defaults.set(minimalProcessing, forKey: "minimalProcessing")
            service.setMinimalProcessing(minimalProcessing)
        }
    }
    @Published var meterMode: MeterMode {
        didSet { defaults.set(meterMode.rawValue, forKey: "meterMode"); updateAnalysis() }
    }
    /// タップして決めた、明るさを測る点（左上 (0,0)〜右下 (1,1)）
    @Published private(set) var meterPoint: CGPoint?
    /// 露出計（自前の測光）
    @Published private(set) var meter: MeterReading?
    /// 点で測った明るさ（タップした所。スポットでまだタップしていなければ中央）
    @Published private(set) var pointReading: MeterReading?

    // マニュアル（このアプリは常にマニュアル。ISO・SS などは触るまで自動）
    @Published var selectedControl: ManualControl? {
        didSet {
            if oldValue != selectedControl { updateAnalysis() }
        }
    }
    /// 像のずれを見て合わせる所（左上 (0,0)〜右下 (1,1)）。最初は中央
    @Published private(set) var focusAidPoint = CGPoint(x: 0.5, y: 0.5)
    /// focusAidPoint にピントが合うレンズの位置。まだ測っていなければ nil
    @Published private(set) var focusTarget: Float? {
        didSet { updateFocusAligned() }
    }
    /// レンズが focusTarget に合っているか
    @Published private(set) var isFocusAligned = false
    @Published private(set) var isMeasuringFocus = false
    /// 枠の中に出す映像
    let focusAidFeed = FocusAidFeed()
    private var previewSize = CGSize.zero
    /// 測るたびに増やす。古い結果を捨てるため
    private var focusMeasurement = 0
    /// グレーと比べる所（左上 (0,0)〜右下 (1,1)）。最初は中央
    @Published private(set) var colorPoint = CGPoint(x: 0.5, y: 0.5)
    /// グレーと比べる所の色（WB かティントを選んでいるときだけ測る）
    @Published private(set) var colorSample: ColorSample?
    /// 白に寄せている途中か
    private var isMatchingWhite = false
    @Published private(set) var manual = ManualSettings()
    @Published private(set) var readout = ExposureReadout()

    // 表示
    @Published private(set) var histogram: Histogram?
    @Published private(set) var peakingImage: CGImage?
    /// レンズを切り替えるあいだ、プレビューに残しておく直前の映像
    @Published private(set) var switchSnapshot: CGImage?
    @Published private(set) var lastThumbnail: UIImage?
    /// 最後に保存した写真（左下の小さな写真を押したときに出す）
    @Published private(set) var lastPhoto: CapturedPhoto?
    @Published var showsPhotoViewer = false
    @Published private(set) var shutterBlink = false
    @Published private(set) var focusMarker: FocusMarker?
    @Published private(set) var toast: String?
    @Published private(set) var capturesInFlight = 0

    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var currentDevice: AVCaptureDevice?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var toastTask: Task<Void, Never>?
    /// これより前は、まだ決めていない値を固定しない（カメラが測り終えるのを待つ）
    private var lockNotBefore = Date.distantFuture
    private let defaults = UserDefaults.standard

    init() {
        CapturedPhoto.deleteAll()
        captureFormat = CaptureFormat(rawValue: defaults.string(forKey: "captureFormat") ?? "") ?? .heif
        preferProRAW = defaults.object(forKey: "preferProRAW") as? Bool ?? true
        showGrid = defaults.object(forKey: "showGrid") as? Bool ?? false
        showLevel = defaults.object(forKey: "showLevel") as? Bool ?? true
        showHistogram = defaults.object(forKey: "showHistogram") as? Bool ?? false
        showPeaking = defaults.object(forKey: "showPeaking") as? Bool ?? false
        focusAid = FocusAid(rawValue: defaults.string(forKey: "focusAid") ?? "") ?? .none
        meterMode = MeterMode(rawValue: defaults.string(forKey: "meterMode") ?? "") ?? .centerWeighted
        minimalProcessing = defaults.object(forKey: "minimalProcessing") as? Bool ?? true
        service.setMinimalProcessing(minimalProcessing)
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
                guard let self, self.readout != readout else { return }
                self.readout = readout
                self.lockUnsetValues()
            }
        }
        service.onAnalysis = { [weak self] analysis in
            Task { @MainActor in self?.apply(analysis) }
        }
        service.onFocusPatch = { [weak self] image in
            Task { @MainActor in
                guard let self, self.focusTarget != nil else { return }
                self.focusAidFeed.image = image
            }
        }
        service.onSwitchSnapshot = { [weak self] image in
            Task { @MainActor in self?.showSwitchSnapshot(image) }
        }
        service.onFailure = { [weak self] message in
            Task { @MainActor in self?.showToast(message) }
        }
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

        // このカメラで手動にできない項目は外し、ISO と SS はこのカメラの範囲に収める
        var fixed = manual
        if !state.capabilities.supportsManualFocus { fixed.lensPosition = nil }
        if !state.capabilities.supportsManualWhiteBalance { fixed.temperature = nil }
        if !state.capabilities.supportsManualExposure { fixed.iso = nil; fixed.shutter = nil }
        if let iso = fixed.iso { fixed.iso = isoStops[ExposureScale.nearestIndex(of: iso, in: isoStops)] }
        if let shutter = fixed.shutter {
            fixed.shutter = shutterStops[ExposureScale.nearestIndex(of: shutter, in: shutterStops)]
        }
        if fixed != manual { updateManual(fixed) }
        // まだ決めていない値は、カメラが明るさなどを測り終えてから固定する
        lockNotBefore = Date().addingTimeInterval(0.8)
        // レンズが変わると、測った位置は使えない
        resetFocusAid()

        setUpRotation()
    }

    private func apply(_ analysis: FrameAnalysis) {
        histogram = showHistogram ? analysis.histogram : nil
        peakingImage = showPeaking ? analysis.peaking : nil
        if meter != analysis.meter { meter = analysis.meter }
        let point = displayedMeterPoint == nil ? nil : analysis.point
        if pointReading != point { pointReading = point }
        let color = displayedColorPoint == nil ? nil : analysis.color
        if colorSample != color { colorSample = color }
    }

    /// 画面に出す、グレーと比べる点。WB かティントを選んでいるときだけ出す
    var displayedColorPoint: CGPoint? {
        selectedControl?.isColor == true && capabilities.supportsManualWhiteBalance ? colorPoint : nil
    }

    /// 像のずれを見て合わせる枠を出すか。ピントを選んでいるときだけ出す
    var showsFocusAid: Bool {
        focusAid != .none && selectedControl == .focus && capabilities.supportsManualFocus
    }

    /// 映像の値を画面に出すときの色空間
    var previewColorSpace: Color.RGBColorSpace {
        currentDevice?.activeColorSpace == .sRGB ? .sRGB : .displayP3
    }

    /// 画面に出す測光点。スポットでまだタップしていなければ中央
    var displayedMeterPoint: CGPoint? {
        meterPoint ?? (meterMode == .spot ? CGPoint(x: 0.5, y: 0.5) : nil)
    }

    /// 露出計の値（自前の測光）。正なら明るすぎ
    var meterOffset: Float { meter?.offset ?? 0 }

    func cycleMeterMode() {
        let all = MeterMode.allCases
        let index = all.firstIndex(of: meterMode) ?? 0
        meterMode = all[(index + 1) % all.count]
    }

    func clearMeterPoint() {
        meterPoint = nil
        updateAnalysis()
    }

    private func updateAnalysis() {
        let histogramOn = showHistogram
        let peakingOn = showPeaking
        var focusPatch: FrameAnalyzer.FocusPatch?
        if showsFocusAid, focusTarget != nil, previewSize.width > 0, previewSize.height > 0 {
            focusPatch = .init(rect: FocusAidGeometry.patchRect(at: focusAidPoint, in: previewSize),
                               pixelWidth: FocusAidGeometry.patchSize(in: previewSize).width * 3)
        }
        service.setAnalysisOptions(histogram: histogramOn, peaking: peakingOn,
                                   meterMode: meterMode, meterPoint: displayedMeterPoint,
                                   colorPoint: displayedColorPoint, focusPatch: focusPatch)
        if focusPatch == nil { focusAidFeed.image = nil }
        if displayedColorPoint == nil { colorSample = nil }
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
        // 画面を横にするとプレビューの角度が変わるので、ピーキング用の映像もそろえる
        service.setAnalysisRotation(angle)
        guard let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    // MARK: - 操作

    func capture() {
        guard authState == .authorized else { return }
        guard !isMeasuringFocus else {
            // 測るあいだはレンズが動いているので、決めたピントで撮れない
            showToast(String(localized: "ピントの位置を測っています。もう一度押してください。"))
            return
        }
        if captureFormat.needsRAW && !capabilities.supportsAnyRAW {
            showToast(String(localized: "このカメラでは RAW を使えないため HEIF で保存します"))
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
        // 保存できなかった写真は出さない（小さな写真と、押して開く写真をいつもそろえる）
        if result.errorMessage == nil {
            lastThumbnail = result.thumbnail
            lastPhoto?.delete()
            lastPhoto = result.photo
        }
        if let message = result.errorMessage {
            showToast(message)
        } else if let note = result.note {
            showToast(note)
        }
    }

    private var snapshotTimeout: Task<Void, Never>?

    private func showSwitchSnapshot(_ image: CGImage?) {
        withAnimation(.easeOut(duration: image == nil ? 0.2 : 0)) { switchSnapshot = image }
        snapshotTimeout?.cancel()
        guard image != nil else { return }
        // 新しい映像の知らせが来なくても、長く残さない
        snapshotTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.showSwitchSnapshot(nil)
        }
    }

    func selectLens(_ lens: LensOption) {
        service.selectLens(id: lens.id)
    }

    func flipCamera() {
        service.flipCamera()
    }

    /// プレビュー上の点をタップしたとき（point はプレビューの座標）。
    /// ふだんはタップした所の明るさを測る。WB かティントを選んでいるときはそこをグレーと比べ、
    /// ピントを選んでいるときは一度だけピントを合わせて、合った位置で手動に固定する
    func tapPreview(at point: CGPoint) {
        switch selectedControl {
        case .whiteBalance, .tint:
            setColorPoint(at: point)
            return
        case .focus:
            break
        default:
            setMeterPoint(at: point)
            return
        }
        if focusAid != .none {
            measureFocusTarget(at: point)
            return
        }
        guard let layer = previewLayer, capabilities.supportsManualFocus else { return }
        let devicePoint = layer.captureDevicePointConverted(fromLayerPoint: point)
        service.focusOnce(at: devicePoint) { [weak self] position in
            Task { @MainActor in self?.setLensPosition(position) }
        }
        focusMarker = FocusMarker(point: point)
    }

    /// タップした所にピントが合う位置を測り、そこからのずれを像で出す（レンズは元の位置に戻す）
    private func measureFocusTarget(at point: CGPoint) {
        guard let layer = previewLayer, capabilities.supportsManualFocus, layer.bounds.width > 0 else { return }
        let size = layer.bounds.size
        focusAidPoint = FocusAidGeometry.clampedPoint(point, in: size)
        focusTarget = nil
        isMeasuringFocus = true
        updateAnalysis()
        if manual.lensPosition == nil { setLensPosition(readout.lensPosition) }

        focusMeasurement += 1
        let measurement = focusMeasurement
        let center = CGPoint(x: focusAidPoint.x * size.width, y: focusAidPoint.y * size.height)
        service.measureFocus(at: layer.captureDevicePointConverted(fromLayerPoint: center)) { [weak self] position in
            Task { @MainActor in
                guard let self, measurement == self.focusMeasurement else { return }
                self.isMeasuringFocus = false
                self.focusTarget = position
                self.updateAnalysis()
            }
        }
    }

    private func updateFocusAligned() {
        let aligned = focusTarget.map {
            FocusAidGeometry.isAligned(lensPosition: currentLensPosition, target: $0, wasAligned: isFocusAligned)
        } ?? false
        if aligned != isFocusAligned { isFocusAligned = aligned }
    }

    /// 測った位置を捨てて、枠を中央に戻す
    private func resetFocusAid() {
        focusMeasurement += 1
        isMeasuringFocus = false
        focusTarget = nil
        focusAidPoint = CGPoint(x: 0.5, y: 0.5)
        updateAnalysis()
    }

    /// プレビューの大きさが変わったとき（起動したときと、向きを変えたとき）
    func previewSizeChanged(to size: CGSize) {
        let turned = (previewSize.width > previewSize.height) != (size.width > size.height)
        let isFirst = previewSize == .zero
        previewSize = size
        // 向きを変えると写っている所も変わるので、測り直してもらう
        if turned, !isFirst { resetFocusAid() } else { updateAnalysis() }
    }

    /// タップした所の明るさを測る（ピントは動かさない）
    private func setMeterPoint(at point: CGPoint) {
        guard let size = previewLayer?.bounds.size, size.width > 0, size.height > 0 else { return }
        // ピーキング用の映像はプレビューと同じ向き・同じ縦横比なので、割合の位置がそのまま使える
        meterPoint = CGPoint(x: min(max(point.x / size.width, 0), 1), y: min(max(point.y / size.height, 0), 1))
        pointReading = nil
        updateAnalysis()
    }

    /// グレーと比べる所を決める（色はダイヤルで自分で合わせる）
    private func setColorPoint(at point: CGPoint) {
        guard let size = previewLayer?.bounds.size, size.width > 0, size.height > 0 else { return }
        colorPoint = CGPoint(x: min(max(point.x / size.width, 0), 1), y: min(max(point.y / size.height, 0), 1))
        colorSample = nil
        updateAnalysis()
    }

    /// グレーと比べている所が白になるように、色温度とティントを決める。
    /// 一度の計算では行き過ぎや不足が出るので、測り直しながら少しずつ寄せる
    func matchWhitePoint() {
        guard capabilities.supportsManualWhiteBalance, !isMatchingWhite else { return }
        isMatchingWhite = true
        Task {
            await runWhiteMatch()
            isMatchingWhite = false
        }
    }

    private func runWhiteMatch() async {
        let point = colorPoint
        for step in 0...Self.whiteMatchSteps {
            let expected = manual
            let result = await withCheckedContinuation { continuation in
                service.whitePoint(at: point) { continuation.resume(returning: $0) }
            }
            // 途中で自分で値を動かしたり、比べる所を変えたりしたら、そこでやめる
            guard manual.temperature == expected.temperature, manual.tint == expected.tint,
                  colorPoint == point, displayedColorPoint != nil else { return }

            switch result {
            case let .success(temperature, tint, cast):
                if cast < ColorSample.tolerance * 0.6 || (step == Self.whiteMatchSteps && cast < ColorSample.tolerance) {
                    // 数字は文字にして渡す（そのまま渡すと「5,500」のように区切りが付く）
                    let kelvin = String(Int(currentTemperature))
                    showToast(String(localized: "丸の所を白にしました（\(kelvin)K・ティント \(Self.tintText(manual.tint))）"))
                    return
                }
                if step == Self.whiteMatchSteps {
                    showToast(String(localized: "合わせきれませんでした。白かグレーの物で試してください。"))
                    return
                }
                var m = manual
                m.temperature = (temperature / 10).rounded() * 10
                m.tint = tint.rounded()
                updateManual(m)
                // 新しい値で写った映像が届くのを待つ
                try? await Task.sleep(for: .milliseconds(180))
            case .tooBright:
                showToast(String(localized: "明るすぎて色を測れません。白い所が飛ばない明るさにしてください。"))
                return
            case .tooDark:
                showToast(String(localized: "暗すぎて色を測れません。もっと明るい白い所をタップしてください。"))
                return
            case .failed:
                showToast(String(localized: "色を読み取れませんでした。"))
                return
            }
        }
    }

    /// 白に寄せるときの、測り直しの回数の上限
    private static let whiteMatchSteps = 10

    static func tintText(_ tint: Float) -> String {
        abs(tint) < 0.5 ? "0" : String(format: "%+.0f", tint)
    }

    /// 撮った写真を見る。まだ何も撮っていなければ写真アプリを開く
    func showLastPhoto() {
        if lastPhoto != nil || capturesInFlight > 0 {
            showsPhotoViewer = true
        } else {
            openPhotos()
        }
    }

    /// 写真アプリを開く。決まった 1 枚を開く方法は iOS にないので、前に見ていた写真が出ることがある
    private func openPhotos() {
        if let url = URL(string: "photos-redirect://") {
            UIApplication.shared.open(url)
        }
    }

    // MARK: - マニュアル値

    private func updateManual(_ new: ManualSettings) {
        manual = new
        updateFocusAligned()
        service.setManual(new)
    }

    var isoStops: [Float] { ExposureScale.isoStops(in: capabilities) }
    var shutterStops: [Double] { ExposureScale.shutterStops(in: capabilities) }

    var currentISO: Float { manual.iso ?? readout.iso }
    var currentShutter: Double { manual.shutter ?? readout.shutter }
    var currentTemperature: Float { manual.temperature ?? readout.temperature }
    var currentLensPosition: Float { manual.lensPosition ?? readout.lensPosition }

    /// 設定の露出値（ISO 100 換算）。EV = log2(F² / SS) − log2(ISO / 100)。
    /// 大きいほど取り込む光が少ない設定（晴天の屋外は 15 前後、明るい室内は 7 前後）
    var settingsEV: Double? {
        let f = Double(capabilities.aperture)
        let t = currentShutter
        let iso = Double(currentISO)
        guard f > 0, t > 0, iso > 0 else { return nil }
        return log2(f * f / t) - log2(iso / 100)
    }

    /// 被写体の明るさ（EV）。設定の EV に露出計のずれを足したもの。
    /// 写真が 1 段明るすぎるなら、被写体は設定より 1 EV 明るい
    var sceneEV: Double? {
        settingsEV.map { $0 + Double(meterOffset) }
    }

    /// 自動はないので、まだ決めていない値は、カメラが測った値（近い段階に丸める）で固定する。
    /// 起動直後と、手動にできなかったカメラから切り替えたときに働く
    private func lockUnsetValues() {
        guard Date() >= lockNotBefore, !readout.isAdjusting, readout.iso > 0, readout.shutter > 0 else { return }
        var m = manual
        if capabilities.supportsManualExposure {
            if m.iso == nil { m.iso = isoStops[ExposureScale.nearestIndex(of: readout.iso, in: isoStops)] }
            if m.shutter == nil {
                m.shutter = shutterStops[ExposureScale.nearestIndex(of: readout.shutter, in: shutterStops)]
            }
        }
        if capabilities.supportsManualWhiteBalance, m.temperature == nil {
            m.temperature = min(max((readout.temperature / 100).rounded() * 100, 2500), 9000)
        }
        if capabilities.supportsManualFocus, m.lensPosition == nil {
            m.lensPosition = readout.lensPosition
        }
        if m != manual { updateManual(m) }
    }

    /// ISO と SS は連動させない（一眼レフの M モードと同じ）
    func setISO(_ value: Float) {
        var m = manual
        m.iso = value
        if m.shutter == nil {
            m.shutter = shutterStops[ExposureScale.nearestIndex(of: readout.shutter, in: shutterStops)]
        }
        updateManual(m)
    }

    func setShutter(_ value: Double) {
        var m = manual
        m.shutter = value
        if m.iso == nil {
            m.iso = isoStops[ExposureScale.nearestIndex(of: readout.iso, in: isoStops)]
        }
        updateManual(m)
    }

    func setTemperature(_ value: Float) {
        var m = manual
        m.temperature = value
        updateManual(m)
    }

    /// ティントの範囲。マイナスで緑、プラスでマゼンタに寄る
    static let tintRange: ClosedRange<Float> = -150...150

    func setTint(_ value: Float) {
        var m = manual
        m.tint = min(max(value.rounded(), Self.tintRange.lowerBound), Self.tintRange.upperBound)
        updateManual(m)
    }

    func setLensPosition(_ value: Float) {
        var m = manual
        m.lensPosition = value
        updateManual(m)
    }

    func isAvailable(_ control: ManualControl) -> Bool {
        switch control {
        case .iso, .shutter: capabilities.supportsManualExposure
        case .whiteBalance, .tint: capabilities.supportsManualWhiteBalance
        case .focus: capabilities.supportsManualFocus
        }
    }

    func valueText(for control: ManualControl) -> String {
        switch control {
        case .iso:
            return currentISO > 0 ? "\(Int(currentISO.rounded()))" : "--"
        case .shutter:
            return ExposureScale.shutterLabel(currentShutter)
        case .whiteBalance:
            return "\(Int((currentTemperature / 50).rounded() * 50))K"
        case .tint:
            return Self.tintText(manual.tint)
        case .focus:
            return manual.lensPosition == nil ? "--" : String(format: "%.2f", currentLensPosition)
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
