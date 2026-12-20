import AVFoundation

/// カメラコントロール（iPhone 16 以降の側面のボタン）を、ISO・SS・露出補正・WB・ピントのダイヤルにする。
/// 軽く 2 回押すと項目を選べ、指を滑らせると値が変わる。
///
/// コントロールの値は「操作を受けるキュー」で書き換える決まりなので、キューはメインにして、
/// 値は必ず範囲内に収めてから入れる（範囲外を入れると例外で落ちる）。
@MainActor
final class CameraControls: NSObject {
    private weak var model: CameraModel?

    private var isoPicker: AVCaptureIndexPicker?
    private var shutterPicker: AVCaptureIndexPicker?
    private var biasPicker: AVCaptureIndexPicker?
    private var whiteBalancePicker: AVCaptureIndexPicker?
    private var focusSlider: AVCaptureSlider?

    private var isoStops: [Float] = []
    private var shutterStops: [Double] = []
    private var biasStops: [Float] = []
    private var temperatureStops: [Float] = []

    /// カメラコントロールを操作中か（操作中は自動の値で表示を動かさない）
    private(set) var isActive = false

    init(model: CameraModel) {
        self.model = model
    }

    /// いまのカメラの範囲に合わせて、コントロールを作り直す
    func makeControls() -> [AVCaptureControl] {
        guard let model else { return [] }
        let caps = model.capabilities
        var controls: [AVCaptureControl] = []

        // ISO
        isoStops = model.isoStops
        let iso = AVCaptureIndexPicker("ISO", symbolName: "camera.aperture",
                                       localizedIndexTitles: isoStops.map { "\(Int($0.rounded()))" })
        iso.setActionQueue(.main) { [weak self] index in
            MainActor.assumeIsolated { self?.selectISO(at: index) }
        }
        iso.isEnabled = caps.supportsManualExposure
        isoPicker = iso
        controls.append(iso)

        // シャッタースピード
        shutterStops = model.shutterStops
        let shutter = AVCaptureIndexPicker("シャッター", symbolName: "timer",
                                           localizedIndexTitles: shutterStops.map(ExposureScale.shutterLabel))
        shutter.setActionQueue(.main) { [weak self] index in
            MainActor.assumeIsolated { self?.selectShutter(at: index) }
        }
        shutter.isEnabled = caps.supportsManualExposure
        shutterPicker = shutter
        controls.append(shutter)

        // 露出補正（1/3 段刻み）
        let lowBias = max(-3, caps.minBias)
        let highBias = min(3, caps.maxBias)
        biasStops = stride(from: -9, through: 9, by: 1).map { Float($0) / 3 }.filter { $0 >= lowBias && $0 <= highBias }
        let bias = AVCaptureIndexPicker("露出補正", symbolName: "plusminus.circle",
                                        localizedIndexTitles: biasStops.map(Self.biasLabel))
        bias.setActionQueue(.main) { [weak self] index in
            MainActor.assumeIsolated { self?.selectBias(at: index) }
        }
        biasPicker = bias
        controls.append(bias)

        // ホワイトバランス（100K 刻み）
        temperatureStops = stride(from: 2500, through: 9000, by: 100).map { Float($0) }
        let whiteBalance = AVCaptureIndexPicker("WB", symbolName: "thermometer.medium",
                                                localizedIndexTitles: temperatureStops.map { "\(Int($0))K" })
        whiteBalance.setActionQueue(.main) { [weak self] index in
            MainActor.assumeIsolated { self?.selectTemperature(at: index) }
        }
        whiteBalance.isEnabled = caps.supportsManualWhiteBalance
        whiteBalancePicker = whiteBalance
        controls.append(whiteBalance)

        // ピント（0 が近く、1 が遠く）
        let focus = AVCaptureSlider("ピント", symbolName: "scope", in: 0...1, step: 0.01)
        focus.setActionQueue(.main) { [weak self] value in
            MainActor.assumeIsolated {
                self?.show(.focus)
                self?.model?.setLensPosition(value)
            }
        }
        focus.isEnabled = caps.supportsManualFocus
        focusSlider = focus
        controls.append(focus)

        sync(force: true)
        return controls
    }

    /// 画面のダイヤルや自動の値に合わせて、コントロールの表示をそろえる
    func sync(force: Bool = false) {
        guard let model, force || !isActive else { return }
        if let isoPicker, !isoStops.isEmpty {
            set(isoPicker, to: ExposureScale.nearestIndex(of: model.currentISO, in: isoStops))
        }
        if let shutterPicker, !shutterStops.isEmpty {
            set(shutterPicker, to: ExposureScale.nearestIndex(of: model.currentShutter, in: shutterStops))
        }
        if let biasPicker, !biasStops.isEmpty {
            set(biasPicker, to: nearestLinearIndex(of: model.manual.bias, in: biasStops))
            // ISO と SS を固定しているあいだは露出補正は効かない
            biasPicker.isEnabled = !model.manual.isFullManualExposure
        }
        if let whiteBalancePicker, !temperatureStops.isEmpty {
            set(whiteBalancePicker, to: nearestLinearIndex(of: model.currentTemperature, in: temperatureStops))
        }
        if let focusSlider {
            let value = min(max(model.currentLensPosition, 0), 1)
            if abs(focusSlider.value - value) > 0.005 { focusSlider.value = value }
        }
    }

    // MARK: - 操作されたとき

    private func selectISO(at index: Int) {
        guard isoStops.indices.contains(index) else { return }
        show(.iso)
        model?.setISO(isoStops[index])
    }

    private func selectShutter(at index: Int) {
        guard shutterStops.indices.contains(index) else { return }
        show(.shutter)
        model?.setShutter(shutterStops[index])
    }

    private func selectBias(at index: Int) {
        guard biasStops.indices.contains(index) else { return }
        show(.exposure)
        model?.setBias(biasStops[index])
    }

    private func selectTemperature(at index: Int) {
        guard temperatureStops.indices.contains(index) else { return }
        show(.whiteBalance)
        model?.setTemperature(temperatureStops[index])
    }

    // MARK: - 補助

    /// カメラコントロールで回している項目を、画面のダイヤルでも選んでおく
    private func show(_ control: ManualControl) {
        if model?.selectedControl != control { model?.selectedControl = control }
    }

    private func set(_ picker: AVCaptureIndexPicker, to index: Int) {
        let clamped = min(max(index, 0), picker.numberOfIndexes - 1)
        if picker.selectedIndex != clamped { picker.selectedIndex = clamped }
    }

    private func nearestLinearIndex(of value: Float, in list: [Float]) -> Int {
        list.indices.min { abs(list[$0] - value) < abs(list[$1] - value) } ?? 0
    }

    private static func biasLabel(_ value: Float) -> String {
        abs(value) < 0.01 ? "±0" : String(format: "%+.1f", value)
    }
}

extension CameraControls: AVCaptureSessionControlsDelegate {
    nonisolated func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {
        MainActor.assumeIsolated { isActive = true }
    }

    nonisolated func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}

    nonisolated func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}

    nonisolated func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {
        MainActor.assumeIsolated {
            isActive = false
            sync()
        }
    }
}
