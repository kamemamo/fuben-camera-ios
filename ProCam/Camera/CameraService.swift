import AVFoundation
import UIKit

/// AVCaptureSession とカメラの設定を受け持つ。
/// セッションとデバイスへの操作はすべて sessionQueue の上で行う。
final class CameraService: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()

    /// カメラを切り替えたとき（どのキューから呼ばれるかは決まっていない）
    var onDeviceChanged: (@Sendable (DeviceState) -> Void)?
    /// 現在の ISO・シャッターなど（約 10 回/秒）
    var onReadout: (@Sendable (ExposureReadout) -> Void)?
    /// ヒストグラムとピーキング
    var onAnalysis: (@Sendable (FrameAnalysis) -> Void)? {
        get { analyzer.onResult }
        set { analyzer.onResult = newValue }
    }
    /// カメラを使えなかったとき
    var onFailure: (@Sendable (String) -> Void)?

    private let sessionQueue = DispatchQueue(label: "procam.session")
    private let analysisQueue = DispatchQueue(label: "procam.analysis", qos: .userInitiated)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let analyzer = FrameAnalyzer()

    private var deviceInput: AVCaptureDeviceInput?
    private var manual = ManualSettings()
    private var isConfigured = false
    private var readoutTimer: DispatchSourceTimer?
    private var subjectAreaObserver: NSObjectProtocol?
    private var inProgress: [Int64: PhotoCaptureProcessor] = [:]

    // MARK: - 起動と停止

    func start() {
        sessionQueue.async { [self] in
            if !isConfigured {
                isConfigured = true
                configureSession()
            }
            guard deviceInput != nil else { return }
            if !session.isRunning { session.startRunning() }
            startReadoutTimer()
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            readoutTimer?.cancel()
            readoutTimer = nil
            if session.isRunning { session.stopRunning() }
        }
    }

    func setAnalysisOptions(histogram: Bool, peaking: Bool) {
        analyzer.options = .init(histogram: histogram, peaking: peaking)
    }

    // MARK: - セッションの組み立て

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .quality
        }

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(analyzer, queue: analysisQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }
        session.commitConfiguration()

        let options = Self.lensDevices(position: .back)
        let initial = options.first { $0.device.deviceType == .builtInWideAngleCamera }?.device
            ?? options.first?.device
            ?? AVCaptureDevice.default(for: .video)
        guard let initial else {
            onFailure?("使えるカメラが見つかりませんでした。")
            return
        }
        switchTo(device: initial)
    }

    /// 物理カメラを 1 つ選んでつなぎ替える
    private func switchTo(device: AVCaptureDevice) {
        session.beginConfiguration()
        let old = deviceInput
        if let old { session.removeInput(old) }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
                deviceInput = input
            } else if let old {
                session.addInput(old)
            }
        } catch {
            if let old { session.addInput(old) }
            onFailure?("カメラを開けませんでした：\(error.localizedDescription)")
        }

        if let connection = videoOutput.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = device.position == .front
            }
        }
        session.commitConfiguration()

        guard let current = deviceInput?.device else { return }

        // ProRAW・最大画素数・同時撮影の可否は、カメラを付けたあとに決める
        let dimensions = current.activeFormat.supportedMaxPhotoDimensions.sorted {
            Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
        }
        if current.isVirtualDevice {
            configureMultiLensCapture(current, dimensions: dimensions)
        } else {
            if photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled {
                photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled = false
            }
            photoOutput.isAppleProRAWEnabled = photoOutput.isAppleProRAWSupported
            if let largest = dimensions.last { photoOutput.maxPhotoDimensions = largest }
        }

        observeSubjectArea(of: current)
        applyFocus(); applyExposure(); applyWhiteBalance()

        let state = DeviceState(
            device: current,
            position: current.position,
            // 3 レンズ同時撮影中はレンズ切り替えボタンを出さない
            lenses: current.isVirtualDevice ? [] : Self.lensDevices(position: current.position).map { $0.option },
            capabilities: capabilities(of: current),
            isMultiLens: current.isVirtualDevice,
            supportsMultiLensCapture: photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled
        )
        onDeviceChanged?(state)
    }

    /// 複数のカメラを束ねたカメラ（トリプルカメラなど）で、全レンズ同時撮影を有効にする
    private func configureMultiLensCapture(_ device: AVCaptureDevice, dimensions: [CMVideoDimensions]) {
        // ProRAW を切ってから、同時撮影が使えるかを確かめる
        photoOutput.isAppleProRAWEnabled = false
        if let largest = dimensions.last { photoOutput.maxPhotoDimensions = largest }
        if !photoOutput.isVirtualDeviceConstituentPhotoDeliverySupported, let smallest = dimensions.first {
            // 最大画素数を下げれば使える場合がある
            photoOutput.maxPhotoDimensions = smallest
        }
        if photoOutput.isVirtualDeviceConstituentPhotoDeliverySupported {
            photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled = true
        }
        print("[ProCam] 同時撮影: \(device.localizedName) レンズ\(device.constituentDevices.count)個 "
              + "対応=\(photoOutput.isVirtualDeviceConstituentPhotoDeliverySupported) "
              + "最大画素=\(photoOutput.maxPhotoDimensions.width)x\(photoOutput.maxPhotoDimensions.height)")

        // プレビューは 1×（広角）の画角にする
        withLockedDevice { device in
            let wideFactor = device.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat(truncating: $0) } ?? 1
            device.videoZoomFactor = min(max(wideFactor, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
        }
    }

    // MARK: - 3 レンズ同時撮影

    /// 3 レンズに入る前に使っていたカメラ（戻るときに使う）
    private var deviceBeforeMultiLens: String?

    /// 同時撮影に使えるカメラ。トリプル → デュアルワイド → デュアルの順に探す
    static func multiLensDevice() -> AVCaptureDevice? {
        for type in [AVCaptureDevice.DeviceType.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera] {
            if let device = AVCaptureDevice.default(type, for: .video, position: .back) { return device }
        }
        return nil
    }

    func setMultiLensMode(_ on: Bool) {
        sessionQueue.async { [self] in
            let current = deviceInput?.device
            if on {
                guard current?.isVirtualDevice != true else { return }
                guard let device = Self.multiLensDevice() else {
                    onFailure?("この iPhone では複数レンズの同時撮影ができません")
                    return
                }
                deviceBeforeMultiLens = current?.uniqueID
                switchTo(device: device)
            } else {
                guard current?.isVirtualDevice == true else { return }
                let previous = deviceBeforeMultiLens.flatMap { AVCaptureDevice(uniqueID: $0) }
                let fallback = Self.lensDevices(position: .back)
                    .first { $0.device.deviceType == .builtInWideAngleCamera }?.device
                guard let device = previous ?? fallback else { return }
                switchTo(device: device)
            }
        }
    }

    private func capabilities(of device: AVCaptureDevice) -> DeviceCapabilities {
        let format = device.activeFormat
        let raw = photoOutput.availableRawPhotoPixelFormatTypes
        return DeviceCapabilities(
            minISO: format.minISO,
            maxISO: format.maxISO,
            minShutter: format.minExposureDuration.seconds,
            maxShutter: min(format.maxExposureDuration.seconds, 1.0),
            minBias: device.minExposureTargetBias,
            maxBias: device.maxExposureTargetBias,
            supportsManualExposure: device.isExposureModeSupported(.custom),
            supportsManualFocus: device.isLockingFocusWithCustomLensPositionSupported,
            supportsManualWhiteBalance: device.isLockingWhiteBalanceWithCustomDeviceGainsSupported,
            supportsProRAW: raw.contains { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) },
            supportsBayerRAW: raw.contains { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
        )
    }

    // MARK: - レンズ

    private struct LensDevice {
        let device: AVCaptureDevice
        let option: LensOption
    }

    /// 物理カメラを画角の広い順に並べ、広角（1×）に対する倍率のラベルを付ける
    private static func lensDevices(position: AVCaptureDevice.Position) -> [LensDevice] {
        let types: [AVCaptureDevice.DeviceType] = position == .front
            ? [.builtInWideAngleCamera]
            : [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera]
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: position).devices
            .sorted { $0.activeFormat.videoFieldOfView > $1.activeFormat.videoFieldOfView }
        let reference = devices.first { $0.deviceType == .builtInWideAngleCamera } ?? devices.first
        let referenceHalf = tan(Double(reference?.activeFormat.videoFieldOfView ?? 70) * .pi / 360)
        return devices.map { device in
            let half = tan(Double(device.activeFormat.videoFieldOfView) * .pi / 360)
            let ratio = half > 0 ? referenceHalf / half : 1
            let label: String
            if device.deviceType == .builtInWideAngleCamera {
                label = "1"
            } else if ratio < 0.95 {
                label = String(format: "%.1f", (ratio * 10).rounded() / 10)
            } else {
                label = "\(Int(ratio.rounded()))"
            }
            return LensDevice(device: device, option: LensOption(id: device.uniqueID, label: label))
        }
    }

    func selectLens(id: String) {
        sessionQueue.async { [self] in
            guard deviceInput?.device.uniqueID != id, let device = AVCaptureDevice(uniqueID: id) else { return }
            switchTo(device: device)
        }
    }

    func flipCamera() {
        sessionQueue.async { [self] in
            let next: AVCaptureDevice.Position = deviceInput?.device.position == .front ? .back : .front
            let list = Self.lensDevices(position: next)
            guard let device = list.first(where: { $0.device.deviceType == .builtInWideAngleCamera })?.device ?? list.first?.device
            else { return }
            switchTo(device: device)
        }
    }

    // MARK: - マニュアル設定

    func setManual(_ new: ManualSettings) {
        sessionQueue.async { [self] in
            let old = manual
            manual = new
            if old.iso != new.iso || old.shutter != new.shutter || old.bias != new.bias { applyExposure() }
            if old.temperature != new.temperature { applyWhiteBalance() }
            if old.lensPosition != new.lensPosition { applyFocus() }
        }
    }

    private func withLockedDevice(_ body: (AVCaptureDevice) -> Void) {
        guard let device = deviceInput?.device else { return }
        do {
            try device.lockForConfiguration()
            body(device)
            device.unlockForConfiguration()
        } catch {
            print("lockForConfiguration に失敗: \(error)")
        }
    }

    private func applyExposure() {
        withLockedDevice { device in
            let format = device.activeFormat
            if manual.iso == nil && manual.shutter == nil {
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                let bias = min(max(manual.bias, device.minExposureTargetBias), device.maxExposureTargetBias)
                device.setExposureTargetBias(bias, completionHandler: nil)
                return
            }
            guard device.isExposureModeSupported(.custom) else { return }
            // 手動露出では露出補正は効かないので、カメラ側は 0 に戻す
            device.setExposureTargetBias(0, completionHandler: nil)
            let iso = clamp(manual.iso ?? device.iso, format.minISO, format.maxISO)
            let seconds = clamp(manual.shutter ?? device.exposureDuration.seconds,
                                format.minExposureDuration.seconds, format.maxExposureDuration.seconds)
            device.setExposureModeCustom(duration: CMTime(seconds: seconds, preferredTimescale: 1_000_000_000),
                                         iso: iso, completionHandler: nil)
        }
    }

    private func applyWhiteBalance() {
        withLockedDevice { device in
            if let kelvin = manual.temperature, device.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
                var gains = device.deviceWhiteBalanceGains(for: .init(temperature: kelvin, tint: 0))
                let maxGain = device.maxWhiteBalanceGain
                gains.redGain = clamp(gains.redGain, 1, maxGain)
                gains.greenGain = clamp(gains.greenGain, 1, maxGain)
                gains.blueGain = clamp(gains.blueGain, 1, maxGain)
                device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
            } else if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }
        }
    }

    private func applyFocus() {
        withLockedDevice { device in
            if let position = manual.lensPosition, device.isLockingFocusWithCustomLensPositionSupported {
                device.setFocusModeLocked(lensPosition: clamp(position, 0, 1), completionHandler: nil)
            } else if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
        }
    }

    // MARK: - タップでピント・露出

    /// devicePoint は (0,0)〜(1,1) のカメラ座標
    func focus(at devicePoint: CGPoint) {
        sessionQueue.async { [self] in
            withLockedDevice { device in
                if manual.lensPosition == nil, device.isFocusPointOfInterestSupported,
                   device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .autoFocus
                }
                if manual.iso == nil, manual.shutter == nil, device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .continuousAutoExposure
                }
                device.isSubjectAreaChangeMonitoringEnabled = true
            }
        }
    }

    /// 被写体が大きく変わったら、ピント・露出の位置を中央の自動に戻す
    private func observeSubjectArea(of device: AVCaptureDevice) {
        if let subjectAreaObserver { NotificationCenter.default.removeObserver(subjectAreaObserver) }
        subjectAreaObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: device, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            sessionQueue.async {
                self.withLockedDevice { device in
                    let center = CGPoint(x: 0.5, y: 0.5)
                    if self.manual.lensPosition == nil, device.isFocusPointOfInterestSupported {
                        device.focusPointOfInterest = center
                        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                    }
                    if self.manual.iso == nil, self.manual.shutter == nil, device.isExposurePointOfInterestSupported {
                        device.exposurePointOfInterest = center
                        device.exposureMode = .continuousAutoExposure
                    }
                    device.isSubjectAreaChangeMonitoringEnabled = false
                }
            }
        }
    }

    // MARK: - 現在値の読み取り

    private func startReadoutTimer() {
        guard readoutTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: sessionQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        readoutTimer = timer
    }

    private func tick() {
        guard let device = deviceInput?.device else { return }
        // カメラの切り替え直後などはゲインが範囲外になることがあり、そのまま渡すと例外で落ちる
        var gains = device.deviceWhiteBalanceGains
        let maxGain = device.maxWhiteBalanceGain
        gains.redGain = clamp(gains.redGain, 1, maxGain)
        gains.greenGain = clamp(gains.greenGain, 1, maxGain)
        gains.blueGain = clamp(gains.blueGain, 1, maxGain)
        let wb = device.temperatureAndTintValues(for: gains)
        let readout = ExposureReadout(
            iso: device.iso,
            shutter: device.exposureDuration.seconds,
            lensPosition: device.lensPosition,
            temperature: wb.temperature,
            meterOffset: device.exposureTargetOffset - (device.exposureMode == .custom ? 0 : device.exposureTargetBias)
        )
        onReadout?(readout)
    }

    // MARK: - 撮影

    func capture(format: CaptureFormat,
                 preferProRAW: Bool,
                 rotationAngle: CGFloat,
                 onWillCapture: @escaping @Sendable () -> Void,
                 completion: @escaping @Sendable (CaptureResult) -> Void) {
        sessionQueue.async { [self] in
            guard session.isRunning else { return }
            if let connection = photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(rotationAngle) {
                connection.videoRotationAngle = rotationAngle
            }

            let (settings, note) = makeSettings(format: format, preferProRAW: preferProRAW)
            let id = settings.uniqueID
            let processor = PhotoCaptureProcessor(note: note, onWillCapture: onWillCapture) { [weak self] result in
                self?.sessionQueue.async { self?.inProgress[id] = nil }
                completion(result)
            }
            inProgress[id] = processor
            photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    private func makeSettings(format: CaptureFormat, preferProRAW: Bool) -> (AVCapturePhotoSettings, String?) {
        if let device = deviceInput?.device, device.isVirtualDevice {
            return makeMultiLensSettings(device: device, format: format)
        }
        let rawTypes = photoOutput.availableRawPhotoPixelFormatTypes
        let proRAW = rawTypes.first { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
        let bayer = rawTypes.first { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }

        var note: String?
        var rawType: OSType?
        if format.needsRAW {
            rawType = preferProRAW ? (proRAW ?? bayer) : (bayer ?? proRAW)
            if rawType == nil {
                note = "このカメラでは RAW を使えないため HEIF で保存しました"
            } else if preferProRAW, proRAW == nil {
                note = "このカメラは ProRAW 非対応のため、通常の RAW で保存しました"
            }
        }

        let codec: AVVideoCodecType = photoOutput.availablePhotoCodecTypes.contains(.hevc) ? .hevc : .jpeg
        let processed: [String: Any] = [AVVideoCodecKey: codec]

        let settings: AVCapturePhotoSettings
        if let rawType {
            settings = format == .rawPlusHeif
                ? AVCapturePhotoSettings(rawPixelFormatType: rawType, processedFormat: processed)
                : AVCapturePhotoSettings(rawPixelFormatType: rawType)
        } else {
            settings = AVCapturePhotoSettings(format: processed)
        }

        let isBayer = rawType.map { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) } ?? false
        if isBayer {
            // 通常の（Bayer）RAW は合成処理をしない。画素数も既定のまま
            settings.photoQualityPrioritization = .speed
        } else {
            settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = .quality
        }

        if let previewType = settings.availablePreviewPhotoPixelFormatTypes.first {
            settings.previewPhotoFormat = [
                kCVPixelBufferPixelFormatTypeKey as String: previewType,
                kCVPixelBufferWidthKey as String: 300,
                kCVPixelBufferHeightKey as String: 300,
            ]
        }
        return (settings, note)
    }

    /// 3 レンズ同時撮影：1 回のシャッターで、束ねた各カメラから 1 枚ずつ受け取る（HEIF のみ）
    private func makeMultiLensSettings(device: AVCaptureDevice, format: CaptureFormat) -> (AVCapturePhotoSettings, String?) {
        let codec: AVVideoCodecType = photoOutput.availablePhotoCodecTypes.contains(.hevc) ? .hevc : .jpeg
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: codec])
        var note: String? = format.needsRAW ? "同時撮影では RAW を使えないため HEIF で保存しました" : nil
        if photoOutput.isVirtualDeviceConstituentPhotoDeliveryEnabled {
            settings.virtualDeviceConstituentPhotoDeliveryEnabledDevices = device.constituentDevices
        } else {
            note = "この設定では同時撮影できないため、1 枚だけ保存しました"
        }
        settings.photoQualityPrioritization = .balanced
        if let previewType = settings.availablePreviewPhotoPixelFormatTypes.first {
            settings.previewPhotoFormat = [
                kCVPixelBufferPixelFormatTypeKey as String: previewType,
                kCVPixelBufferWidthKey as String: 300,
                kCVPixelBufferHeightKey as String: 300,
            ]
        }
        return (settings, note)
    }
}

private func clamp<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T {
    min(max(value, low), high)
}
