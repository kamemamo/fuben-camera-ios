import AVFoundation
import CoreImage
import QuartzCore

/// プレビュー映像からヒストグラムとピーキング（ピントの合った輪郭）を作る
final class FrameAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Options: Equatable {
        var histogram = false
        var peaking = false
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
    private var lastTime: CFTimeInterval = 0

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
        let options = self.options
        guard options.histogram || options.peaking else { return }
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
        onResult?(result)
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
