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
    /// ピントを合わせる枠に出す映像
    var onFocusPatch: (@Sendable (CGImage?) -> Void)? {
        get { analyzer.onFocusPatch }
        set { analyzer.onFocusPatch = newValue }
    }
    /// レンズを切り替える直前の映像（nil は「新しいレンズの映像がそろったので消してよい」）
    var onSwitchSnapshot: (@Sendable (CGImage?) -> Void)?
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

    /// ピーキング用の映像の回転。プレビューと同じ角度にして、重ねたときに向きをそろえる
    private var analysisRotation: CGFloat = 90

    func setAnalysisRotation(_ angle: CGFloat) {
        sessionQueue.async { [self] in
            analysisRotation = angle
            if let connection = videoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }

    // MARK: - 画像処理

    /// 画像処理を最小にする（合成なし・全体に同じトーンカーブ）。
    /// 手動で決めた露出が、そのまま写真に出るようにするため
    private var minimalProcessing = true

    func setMinimalProcessing(_ on: Bool) {
        sessionQueue.async { [self] in
            minimalProcessing = on
            applyProcessing()
        }
    }

    private func applyProcessing() {
        let minimal = minimalProcessing
        withLockedDevice { device in
            // 場所ごとに明るさを変えるトーンマッピングをやめ、画面全体に同じカーブをかける
            if device.activeFormat.isGlobalToneMappingSupported {
                device.isGlobalToneMappingEnabled = minimal
            }
            // 明暗差の大きい場面で自動で入るビデオ HDR を止める
            device.automaticallyAdjustsVideoHDREnabled = !minimal
            if minimal, device.activeFormat.isVideoHDRSupported {
                device.isVideoHDREnabled = false
            }
        }
    }

    func setAnalysisOptions(histogram: Bool, peaking: Bool, meterMode: MeterMode, meterPoint: CGPoint?,
                            colorPoint: CGPoint?, focusPatch: FrameAnalyzer.FocusPatch?) {
        analyzer.options = .init(histogram: histogram, peaking: peaking, meterMode: meterMode, meterPoint: meterPoint,
                                 colorPoint: colorPoint, focusPatch: focusPatch)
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
            onFailure?(String(localized: "使えるカメラが見つかりませんでした。"))
            return
        }
        switchTo(device: initial)
    }

    /// 物理カメラを 1 つ選んでつなぎ替える
    private func switchTo(device: AVCaptureDevice) {
        focusGeneration += 1  // 合わせている途中のピントは捨てる
        isMeasuringFocus = false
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
            onFailure?(String(localized: "カメラを開けませんでした：\(error.localizedDescription)"))
        }

        // 映像が流れ始める前に手動の値を入れておく（自動の明るさで始まって、ずれて見えないように）
        applyFocus(); applyExposure(); applyWhiteBalance(); applyProcessing()

        if let connection = videoOutput.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(analysisRotation) { connection.videoRotationAngle = analysisRotation }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = device.position == .front
            }
        }
        session.commitConfiguration()

        guard let current = deviceInput?.device else { return }

        // ProRAW と最大画素数はカメラを付けたあとに決める
        photoOutput.isAppleProRAWEnabled = photoOutput.isAppleProRAWSupported
        let largest = current.activeFormat.supportedMaxPhotoDimensions.max {
            Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
        }
        if let largest { photoOutput.maxPhotoDimensions = largest }

        observeSubjectArea(of: current)
        // セッションの設定でカメラの形式が変わると値が戻ることがあるので、もう一度入れる
        applyFocus(); applyExposure(); applyWhiteBalance(); applyProcessing()

        let state = DeviceState(
            device: current,
            position: current.position,
            lenses: Self.lensDevices(position: current.position).map { $0.option },
            capabilities: capabilities(of: current)
        )
        onDeviceChanged?(state)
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
            supportsBayerRAW: raw.contains { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) },
            aperture: device.lensAperture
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
            } else if device.deviceType == .builtInUltraWideCamera {
                // 画角の比では約 0.54 になるが、標準カメラと同じ呼び方にそろえる
                label = "0.5"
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
            switchKeepingPreview(to: device)
        }
    }

    func flipCamera() {
        sessionQueue.async { [self] in
            let next: AVCaptureDevice.Position = deviceInput?.device.position == .front ? .back : .front
            let list = Self.lensDevices(position: next)
            guard let device = list.first(where: { $0.device.deviceType == .builtInWideAngleCamera })?.device ?? list.first?.device
            else { return }
            switchKeepingPreview(to: device)
        }
    }

    /// 切り替えのたびに増やす。古い切り替えの続きを捨てるため
    private var switchGeneration = 0

    /// 切り替え直前の映像をプレビューに残してからカメラをつなぎ替え、
    /// 新しいカメラの映像がそろったら残した映像を消してもらう（途中で画面が黒くならないように）
    private func switchKeepingPreview(to device: AVCaptureDevice) {
        switchGeneration += 1
        let generation = switchGeneration
        guard session.isRunning else {
            switchTo(device: device)
            return
        }
        var started = false
        let start = { [self] in
            guard !started, generation == switchGeneration else { return }
            started = true
            switchTo(device: device)
            analyzer.notifyAfterFrames(4) { [weak self] in
                self?.onSwitchSnapshot?(nil)
            }
        }
        analyzer.requestSnapshot { [weak self] image in
            guard let self else { return }
            onSwitchSnapshot?(image)
            sessionQueue.async { start() }
        }
        // 映像が届かないときも切り替えは進める
        sessionQueue.asyncAfter(deadline: .now() + .milliseconds(250)) { start() }
    }

    // MARK: - マニュアル設定

    func setManual(_ new: ManualSettings) {
        sessionQueue.async { [self] in
            let old = manual
            manual = new
            if old.iso != new.iso || old.shutter != new.shutter { applyExposure() }
            if old.temperature != new.temperature || old.tint != new.tint { applyWhiteBalance() }
            // 正解の位置を測っているあいだは動かさず、測り終えてからまとめて動かす
            if old.lensPosition != new.lensPosition, !isMeasuringFocus { applyFocus() }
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
            // 露出補正は使わない（露出計の基準を 0 にそろえる）
            device.setExposureTargetBias(0, completionHandler: nil)
            // 起動直後は自動で明るさを測り、その値を手動の初期値にする
            if manual.iso == nil && manual.shutter == nil {
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                return
            }
            guard device.isExposureModeSupported(.custom) else { return }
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
                var gains = device.deviceWhiteBalanceGains(for: .init(temperature: kelvin, tint: manual.tint))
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

    // MARK: - タップした所を白にする

    /// point（プレビューの左上 (0,0)〜右下 (1,1)）の色が白（無彩色）になる色温度とティントを求める。
    /// いまのゲインで写った色の偏りを、赤と青のゲインで打ち消す。
    /// ゲインを変えると、そのあとの色の処理（色を鮮やかにする変換など）で画面の色は 2〜3 倍動くので、
    /// 控えめに直した値を返す。呼ぶ側は、測り直しながら何度か呼んで合わせる
    func whitePoint(at point: CGPoint, completion: @escaping @Sendable (WhitePointResult) -> Void) {
        analyzer.requestSample(at: point) { [weak self] sample in
            guard let self else { return }
            sessionQueue.async {
                completion(self.computeWhitePoint(from: sample))
            }
        }
    }

    private func computeWhitePoint(from sample: ColorSample?) -> WhitePointResult {
        guard let sample, let device = deviceInput?.device else { return .failed }
        if sample.isTooBright { return .tooBright }
        if sample.isTooDark { return .tooDark }
        let linear = sample.linear

        let current = device.deviceWhiteBalanceGains
        var gains = AVCaptureDevice.WhiteBalanceGains(
            redGain: current.redGain * pow(linear.y / linear.x, 0.35),
            greenGain: current.greenGain,
            blueGain: current.blueGain * pow(linear.y / linear.z, 0.35)
        )
        // ゲインは 1 以上でなければならないので、いちばん小さいものを 1 にそろえる
        let smallest = min(gains.redGain, gains.greenGain, gains.blueGain)
        gains.redGain /= smallest
        gains.greenGain /= smallest
        gains.blueGain /= smallest
        let maxGain = device.maxWhiteBalanceGain
        gains.redGain = clamp(gains.redGain, 1, maxGain)
        gains.greenGain = clamp(gains.greenGain, 1, maxGain)
        gains.blueGain = clamp(gains.blueGain, 1, maxGain)

        let values = device.temperatureAndTintValues(for: gains)
        return .success(temperature: clamp(values.temperature, 2500, 9000), tint: clamp(values.tint, -150, 150),
                        cast: max(abs(sample.warmth), abs(sample.magenta)))
    }

    // MARK: - タップでピント

    /// タップのたびに増やす。古いタップの結果を捨てるため
    private var focusGeneration = 0

    /// タップした所に一度だけピントを合わせ、合った位置を返す（その位置で手動に固定するため）。
    /// devicePoint は (0,0)〜(1,1) のカメラ座標
    func focusOnce(at devicePoint: CGPoint, completion: @escaping @Sendable (Float) -> Void) {
        sessionQueue.async { [self] in
            guard let device = deviceInput?.device,
                  device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) else { return }
            focusGeneration += 1
            isMeasuringFocus = false
            let generation = focusGeneration
            withLockedDevice { device in
                device.focusPointOfInterest = devicePoint
                device.focusMode = .autoFocus
            }
            waitForFocus(generation: generation, started: .now()) { position, _ in completion(position) }
        }
    }

    /// 正解の位置を測っている途中か（sessionQueue の上で使う）
    private var isMeasuringFocus = false

    /// タップした所にピントが合う位置だけを測り、レンズは手動で決めた位置に戻す。
    /// 像のずれを出すため（合わせるのは自分でする）。測れないカメラでは nil を返す
    func measureFocus(at devicePoint: CGPoint, completion: @escaping @Sendable (Float?) -> Void) {
        sessionQueue.async { [self] in
            guard let device = deviceInput?.device,
                  device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) else {
                completion(nil)
                return
            }
            focusGeneration += 1
            isMeasuringFocus = true
            let generation = focusGeneration
            withLockedDevice { device in
                device.focusPointOfInterest = devicePoint
                device.focusMode = .autoFocus
            }
            waitForFocus(generation: generation, started: .now()) { [self] position, finished in
                isMeasuringFocus = false
                applyFocus()
                // 合い終わっていない位置を正解にすると、ぼけた所で像がそろってしまう
                completion(finished ? position : nil)
            }
        }
    }

    /// ピントが合い終わるのを待つ。合い終わると、カメラが focusMode を .locked に変える。
    /// isAdjustingFocus だけを見ると、動き始めが遅いときに、動く前の位置を合った位置と取り違える。
    /// 3 秒で打ち切り、そのときは completion の 2 つ目を false にする
    private func waitForFocus(generation: Int, started: DispatchTime,
                              completion: @escaping @Sendable (Float, Bool) -> Void) {
        sessionQueue.asyncAfter(deadline: .now() + .milliseconds(50)) { [self] in
            guard generation == focusGeneration, let device = deviceInput?.device else { return }
            let elapsed = DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds
            let finished = device.focusMode == .locked && !device.isAdjustingFocus && elapsed >= 200_000_000
            if !finished && elapsed < 3_000_000_000 {
                waitForFocus(generation: generation, started: started, completion: completion)
                return
            }
            completion(device.lensPosition, finished)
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
            meterOffset: device.exposureTargetOffset - (device.exposureMode == .custom ? 0 : device.exposureTargetBias),
            isAdjusting: device.isAdjustingExposure || device.isAdjustingWhiteBalance || device.isAdjustingFocus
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
        let rawTypes = photoOutput.availableRawPhotoPixelFormatTypes
        let proRAW = rawTypes.first { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
        let bayer = rawTypes.first { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }

        var note: String?
        var rawType: OSType?
        if format.needsRAW {
            // ProRAW は複数枚を合成するので、処理を最小にするときは通常の（Bayer）RAW を使う
            let wantsProRAW = preferProRAW && !minimalProcessing
            rawType = wantsProRAW ? (proRAW ?? bayer) : (bayer ?? proRAW)
            if rawType == nil {
                note = String(localized: "このカメラでは RAW を使えないため HEIF で保存しました")
            } else if wantsProRAW, proRAW == nil {
                note = String(localized: "このカメラは ProRAW 非対応のため、通常の RAW で保存しました")
            } else if !wantsProRAW, bayer == nil {
                note = String(localized: "このカメラは通常の RAW 非対応のため、ProRAW で保存しました")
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
            // .quality は Smart HDR や Deep Fusion などで複数枚を合成する。.speed は 1 枚だけ
            settings.photoQualityPrioritization = minimalProcessing ? .speed : .quality
        }
        if minimalProcessing, photoOutput.isContentAwareDistortionCorrectionSupported {
            // 超広角のゆがみを写っている物に合わせて直す処理も止める
            settings.isAutoContentAwareDistortionCorrectionEnabled = false
        }

        if rawType != nil, settings.availableRawEmbeddedThumbnailPhotoCodecTypes.contains(.jpeg) {
            // RAW に小さな画像を入れておく。ないと、撮った直後の写真の一覧で灰色になる。
            // 長い辺が 2048 より小さいと使われない
            settings.rawEmbeddedThumbnailPhotoFormat = [
                AVVideoCodecKey: AVVideoCodecType.jpeg,
                AVVideoWidthKey: 2560,
                AVVideoHeightKey: 1920,
            ]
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
}

private func clamp<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T {
    min(max(value, low), high)
}
