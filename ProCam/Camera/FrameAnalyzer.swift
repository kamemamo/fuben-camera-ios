import AVFoundation
import CoreImage
import QuartzCore

/// プレビュー映像からヒストグラムとピーキング（ピントの合った輪郭）を作る
final class FrameAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Options: Equatable {
        var histogram = false
        var peaking = false
        var meterMode: MeterMode = .centerWeighted
        /// 明るさを測る点（左上 (0,0)〜右下 (1,1)）。nil なら点では測らない
        var meterPoint: CGPoint?
        /// グレーと比べる色を読む点。nil なら読まない
        var colorPoint: CGPoint?
        /// ピントを合わせる枠に出す映像。nil なら切り出さない
        var focusPatch: FocusPatch?
    }

    /// 切り出す範囲（左上 (0,0)〜右下 (1,1)。はみ出してもよい）と、画像の幅（ピクセル）
    struct FocusPatch: Equatable {
        var rect: CGRect
        var pixelWidth: CGFloat
    }

    /// ピントを合わせる枠に出す映像（フレームごと）
    var onFocusPatch: (@Sendable (CGImage?) -> Void)? {
        get { lock.withLock { _onFocusPatch } }
        set { lock.withLock { _onFocusPatch = newValue } }
    }

    var onResult: (@Sendable (FrameAnalysis) -> Void)? {
        get { lock.withLock { _onResult } }
        set { lock.withLock { _onResult = newValue } }
    }

    var options: Options {
        get { lock.withLock { _options } }
        set { lock.withLock { _options = newValue } }
    }

    private let lock = NSLock()
    private var _options = Options()
    private var _onResult: (@Sendable (FrameAnalysis) -> Void)?
    private var _onFocusPatch: (@Sendable (CGImage?) -> Void)?
    private var lastTime: CFTimeInterval = 0
    private var _sampleRequest: SampleRequest?
    private var _snapshotRequest: (@Sendable (CGImage?) -> Void)?
    private var _settle: (remaining: Int, completion: @Sendable () -> Void)?

    /// 次のフレームを画像にして渡す（レンズを切り替えるあいだ、プレビューに残しておくため）
    func requestSnapshot(completion: @escaping @Sendable (CGImage?) -> Void) {
        lock.withLock { _snapshotRequest = completion }
    }

    /// これから count 枚のフレームが届いたら知らせる（新しいカメラの映像がそろったことを知るため）
    func notifyAfterFrames(_ count: Int, completion: @escaping @Sendable () -> Void) {
        lock.withLock { _settle = (count, completion) }
    }

    /// 色を読む場所（画像の左上が (0,0)、右下が (1,1)）と、読んだ色を渡す先
    private struct SampleRequest {
        let point: CGPoint
        let completion: @Sendable (ColorSample?) -> Void
    }

    /// 次のフレームで、point のまわりの色を読む
    func requestSample(at point: CGPoint, completion: @escaping @Sendable (ColorSample?) -> Void) {
        lock.withLock { _sampleRequest = SampleRequest(point: point, completion: completion) }
    }

    /// 色管理をしない（映像の値そのままで測る）
    private let context = CIContext(options: [
        .workingColorSpace: NSNull(),
        .outputColorSpace: NSNull(),
        .cacheIntermediates: false,
    ])
    private let deviceRGB = CGColorSpaceCreateDeviceRGB()

    private static let binCount = 64
    /// 解析に使う画像の幅（ピクセル）
    private static let analysisWidth: CGFloat = 540
    /// 1 秒あたりの解析回数
    private static let rate: CFTimeInterval = 12
    /// ピーキングの感度（小さいほど多くの輪郭に色が付く）
    private static let peakingThreshold: Float = 0.28

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        if let request = lock.withLock({ () -> SampleRequest? in
            defer { _sampleRequest = nil }
            return _sampleRequest
        }) {
            let sample = CMSampleBufferGetImageBuffer(sampleBuffer).flatMap {
                colorSample(of: CIImage(cvPixelBuffer: $0), at: request.point)
            }
            request.completion(sample)
        }

        if let completion = lock.withLock({ () -> (@Sendable (CGImage?) -> Void)? in
            defer { _snapshotRequest = nil }
            return _snapshotRequest
        }) {
            completion(CMSampleBufferGetImageBuffer(sampleBuffer).flatMap(snapshot(of:)))
        }
        if let settled = lock.withLock({ () -> (@Sendable () -> Void)? in
            guard var settle = _settle else { return nil }
            settle.remaining -= 1
            if settle.remaining > 0 {
                _settle = settle
                return nil
            }
            _settle = nil
            return settle.completion
        }) {
            settled()
        }

        let options = self.options
        // 像のずれを見て合わせるので、なめらかに動くように、下の解析より多く作る
        if let patch = options.focusPatch, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
            onFocusPatch?(focusPatch(patch, of: pixelBuffer))
        }
        let now = CACurrentMediaTime()
        guard now - lastTime >= 1 / Self.rate else { return }
        lastTime = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let full = CIImage(cvPixelBuffer: pixelBuffer)
        let scale = min(1, Self.analysisWidth / full.extent.width)
        let image = full.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        var result = FrameAnalysis()
        if options.histogram { result.histogram = histogram(of: image) }
        if options.peaking { result.peaking = peaking(of: image) }
        meter(image, options: options, into: &result)
        if let point = options.colorPoint { result.color = colorSample(of: image, at: point) }
        onResult?(result)
    }

    private func snapshot(of pixelBuffer: CVPixelBuffer) -> CGImage? {
        let full = CIImage(cvPixelBuffer: pixelBuffer)
        let scale = min(1, 720 / full.extent.width)
        let image = full.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: deviceRGB)
    }

    private func focusPatch(_ patch: FocusPatch, of pixelBuffer: CVPixelBuffer) -> CGImage? {
        let full = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = full.extent
        // CIImage は左下が原点なので、上下を入れ替える
        let rect = CGRect(x: patch.rect.minX * extent.width, y: (1 - patch.rect.maxY) * extent.height,
                          width: patch.rect.width * extent.width, height: patch.rect.height * extent.height)
        let scale = min(1, patch.pixelWidth / rect.width)
        // プレビューの外にはみ出した所は、端の色で埋める
        let image = full.clampedToExtent().cropped(to: rect)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let output = CGRect(x: rect.minX * scale, y: rect.minY * scale,
                            width: (rect.width * scale).rounded(), height: (rect.height * scale).rounded())
        let result = context.createCGImage(image, from: output, format: .RGBA8, colorSpace: deviceRGB)
        // まわりのプレビューと同じ色に見えるように、映像の色空間を付ける
        guard let space = CVImageBufferGetColorSpace(pixelBuffer)?.takeUnretainedValue() else { return result }
        return result?.copy(colorSpace: space) ?? result
    }

    /// point のまわり（短い辺の 3% 四方）の色の平均と最大
    private func colorSample(of image: CIImage, at point: CGPoint) -> ColorSample? {
        let extent = image.extent
        let size = max(4, min(extent.width, extent.height) * 0.03)
        // CIImage は左下が原点なので、上下を入れ替える
        let center = CGPoint(x: extent.minX + point.x * extent.width,
                             y: extent.minY + (1 - point.y) * extent.height)
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            .intersection(extent)
        guard !rect.isEmpty else { return nil }

        func read(_ filter: String) -> SIMD3<Float> {
            let output = image.applyingFilter(filter, parameters: [kCIInputExtentKey: CIVector(cgRect: rect)])
            var pixel = [Float](repeating: 0, count: 4)
            pixel.withUnsafeMutableBytes { buffer in
                guard let base = buffer.baseAddress else { return }
                context.render(output, toBitmap: base, rowBytes: 4 * MemoryLayout<Float>.size,
                               bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
            }
            return SIMD3(pixel[0], pixel[1], pixel[2])
        }
        return ColorSample(average: read("CIAreaAverage"), maximum: read("CIAreaMaximum"))
    }

    // MARK: - 測光

    /// 18% グレー。ガンマを外した明るさがこの値なら、ゾーン V に写る
    private static let middleGray: Float = 0.18

    private func meter(_ image: CIImage, options: Options, into result: inout FrameAnalysis) {
        let extent = image.extent
        // ガンマを外して光の量に直してから平均する（見た目の値のまま平均すると暗めに出る）
        let linear = image.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 2.2])

        if let point = options.meterPoint {
            result.point = spotReading(image: image, linear: linear, at: point)
        }
        switch options.meterMode {
        case .average:
            result.meter = reading(luminance(average(linear, in: extent)))
        case .centerWeighted:
            // 中央（縦横それぞれ半分の範囲）を 75%、全体を 25% の重みで合わせる
            let center = extent.insetBy(dx: extent.width / 4, dy: extent.height / 4)
            let value = 0.75 * luminance(average(linear, in: center)) + 0.25 * luminance(average(linear, in: extent))
            result.meter = reading(value)
        case .spot:
            result.meter = result.point
                ?? spotReading(image: image, linear: linear, at: CGPoint(x: 0.5, y: 0.5))
        }
    }

    /// point のまわり（短い辺の 4% 四方）を測る
    private func spotReading(image: CIImage, linear: CIImage, at point: CGPoint) -> MeterReading? {
        let extent = image.extent
        let size = max(4, min(extent.width, extent.height) * 0.04)
        // CIImage は左下が原点なので、上下を入れ替える
        let center = CGPoint(x: extent.minX + point.x * extent.width,
                             y: extent.minY + (1 - point.y) * extent.height)
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            .intersection(extent)
        guard !rect.isEmpty else { return nil }
        var result = reading(luminance(average(linear, in: rect)))
        // どれかの色が上限に届いていたら、本当の明るさはわからない
        if (areaValue("CIAreaMaximum", of: image, in: rect).max() ?? 0) > 0.98 { result.isClipped = true }
        return result
    }

    private func reading(_ luminance: Float) -> MeterReading {
        let crushed = luminance < 0.0015
        return MeterReading(offset: log2(max(luminance, 0.0001) / Self.middleGray), isCrushed: crushed)
    }

    private func luminance(_ rgb: [Float]) -> Float {
        0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
    }

    private func average(_ image: CIImage, in rect: CGRect) -> [Float] {
        areaValue("CIAreaAverage", of: image, in: rect)
    }

    private func areaValue(_ filter: String, of image: CIImage, in rect: CGRect) -> [Float] {
        let output = image.applyingFilter(filter, parameters: [kCIInputExtentKey: CIVector(cgRect: rect)])
        var pixel = [Float](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            context.render(output, toBitmap: base, rowBytes: 4 * MemoryLayout<Float>.size,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
        }
        return Array(pixel[0..<3])
    }

    private func histogram(of image: CIImage) -> Histogram? {
        let count = Self.binCount
        let output = image.applyingFilter("CIAreaHistogram", parameters: [
            kCIInputExtentKey: CIVector(cgRect: image.extent),
            "inputCount": count,
            "inputScale": 1.0,
        ])
        var bins = [Float](repeating: 0, count: count * 4)
        bins.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            context.render(output, toBitmap: base, rowBytes: count * 4 * MemoryLayout<Float>.size,
                           bounds: CGRect(x: 0, y: 0, width: count, height: 1),
                           format: .RGBAf, colorSpace: nil)
        }
        var red = [Float](repeating: 0, count: count)
        var green = red
        var blue = red
        for i in 0..<count {
            red[i] = bins[i * 4]
            green[i] = bins[i * 4 + 1]
            blue[i] = bins[i * 4 + 2]
        }
        // 両端（白飛び・黒つぶれ）の山で全体が潰れないよう、内側の最大値で揃える
        let inner = 1..<(count - 1)
        let peak = max(red[inner].max() ?? 0, green[inner].max() ?? 0, blue[inner].max() ?? 0)
        guard peak > 0 else { return nil }
        func normalize(_ values: [Float]) -> [Float] { values.map { min($0 / peak, 1) } }
        return Histogram(red: normalize(red), green: normalize(green), blue: normalize(blue))
    }

    private func peaking(of image: CIImage) -> CGImage? {
        let edges = image
            .applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 2.5])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
            .applyingFilter("CIColorThreshold", parameters: ["inputThreshold": Self.peakingThreshold])
        // 白い輪郭だけを赤く残し、それ以外は透明にする
        let colored = edges.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 1, y: 0, z: 0, w: 0),
        ])
        return context.createCGImage(colored, from: image.extent, format: .RGBA8, colorSpace: deviceRGB)
    }
}
