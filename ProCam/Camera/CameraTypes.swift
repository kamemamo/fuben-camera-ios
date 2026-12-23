import AVFoundation
import UIKit

/// 保存形式
enum CaptureFormat: String, CaseIterable, Identifiable, Sendable {
    case heif
    case raw
    case rawPlusHeif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heif: "HEIF"
        case .raw: "RAW"
        case .rawPlusHeif: "RAW+HEIF"
        }
    }

    var needsRAW: Bool { self != .heif }
}

/// レンズ切り替えボタン 1 つ分
struct LensOption: Identifiable, Equatable, Sendable {
    let id: String      // AVCaptureDevice.uniqueID
    let label: String   // "0.5" / "1" / "5" など
}

/// いま使っているカメラで調整できる範囲
struct DeviceCapabilities: Equatable, Sendable {
    var minISO: Float = 50
    var maxISO: Float = 3200
    var minShutter: Double = 1.0 / 8000
    var maxShutter: Double = 1.0 / 3
    var minBias: Float = -8
    var maxBias: Float = 8
    var supportsManualExposure = true
    var supportsManualFocus = true
    var supportsManualWhiteBalance = true
    var supportsProRAW = false
    var supportsBayerRAW = false
    /// レンズの F 値（iPhone は絞りが固定なので変えられない）
    var aperture: Float = 0

    var supportsAnyRAW: Bool { supportsProRAW || supportsBayerRAW }
}

/// カメラが自動で決めている現在値（表示用）
struct ExposureReadout: Equatable, Sendable {
    var iso: Float = 0
    var shutter: Double = 0
    var lensPosition: Float = 0
    var temperature: Float = 5500
    /// 露出計：目標の明るさからのずれ（EV）。正なら明るすぎ
    var meterOffset: Float = 0
    /// カメラが露出・WB・ピントを合わせている途中か
    var isAdjusting = false
}

/// 手動で固定している値。自動はなく、nil は「まだ決めていない」
/// （起動直後や、そのカメラで手動にできない項目）
struct ManualSettings: Equatable, Sendable {
    var iso: Float?
    var shutter: Double?
    var temperature: Float?
    /// 緑〜マゼンタのずれ（−150〜+150、最初は 0）。ダイヤルか、タップした所を白にしたときに決まる
    var tint: Float = 0
    var lensPosition: Float?

    var isFullManualExposure: Bool { iso != nil && shutter != nil }
}

/// 映像の一部の色（値は 0〜1、ガンマのかかったまま）
struct ColorSample: Equatable, Sendable {
    var average: SIMD3<Float>
    var maximum: SIMD3<Float>

    /// ガンマを外して光の量に直した色
    var linear: SIMD3<Float> {
        SIMD3(pow(max(average.x, 0), 2.2), pow(max(average.y, 0), 2.2), pow(max(average.z, 0), 2.2))
    }

    /// 飛んでいる色は本当の比がわからない
    var isTooBright: Bool { maximum.max() > 0.97 }
    /// 暗すぎる色は、ノイズで比があてにならない
    var isTooDark: Bool { gray < 0.09 || average.min() < 0.03 }

    /// 青〜黄の偏り（段）。プラスなら黄、マイナスなら青に寄っている
    var warmth: Float { log2(linear.x / linear.z) }
    /// 緑〜マゼンタの偏り（段）。プラスならマゼンタ、マイナスなら緑に寄っている
    var magenta: Float { log2((linear.x * linear.z).squareRoot() / linear.y) }

    /// 同じ明るさのグレーの値（ガンマのかかったまま）
    var gray: Float {
        pow(0.2126 * linear.x + 0.7152 * linear.y + 0.0722 * linear.z, 1 / 2.2)
    }

    /// これより偏りが小さければ、合っているとみなす（段）
    static let tolerance: Float = 0.07
}

/// 白にするための次の値を求めた結果
enum WhitePointResult: Sendable {
    /// cast は、いまの設定で残っている色の偏り（段）
    case success(temperature: Float, tint: Float, cast: Float)
    case tooBright
    case tooDark
    case failed
}

/// カメラを切り替えたときに UI へ伝える情報
struct DeviceState: @unchecked Sendable {
    let device: AVCaptureDevice
    let position: AVCaptureDevice.Position
    let lenses: [LensOption]
    let capabilities: DeviceCapabilities
}

/// 1 回の撮影結果
struct CaptureResult: @unchecked Sendable {
    var thumbnail: UIImage?
    /// 保存できたときだけ入る
    var photo: CapturedPhoto?
    var errorMessage: String?
    var note: String?
}

/// ヒストグラム（RGB 各 64 段階、0〜1 に正規化済み）
struct Histogram: Equatable, Sendable {
    var red: [Float]
    var green: [Float]
    var blue: [Float]
}

/// 映像フレームの解析結果
struct FrameAnalysis: @unchecked Sendable {
    var histogram: Histogram?
    var peaking: CGImage?
    /// 露出計（選んだ測り方で測った明るさ）
    var meter: MeterReading?
    /// タップした所の明るさ
    var point: MeterReading?
    /// グレーと比べる所の色
    var color: ColorSample?
}

/// 測り方
enum MeterMode: String, CaseIterable, Identifiable, Sendable {
    case average, centerWeighted, spot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .average: String(localized: "平均")
        case .centerWeighted: String(localized: "中央重点")
        case .spot: String(localized: "スポット")
        }
    }

    /// 露出計のボタンに出す名前（英語では「Center-weighted」が収まらないので短くする）
    var shortTitle: String {
        switch self {
        case .centerWeighted: String(localized: "中央重点（短い表示）", defaultValue: "中央重点")
        case .average, .spot: title
        }
    }
}

/// 自前の測光の結果。18% グレー（ゾーン V）に写る明るさを 0 として、何段明るいか
struct MeterReading: Equatable, Sendable {
    var offset: Float
    /// 白飛びしていて、本当はもっと明るいかもしれない
    var isClipped = false
    /// 暗すぎて測れない
    var isCrushed = false

    var offsetText: String {
        if isCrushed { return String(localized: "暗すぎ") }
        let text = abs(offset) < 0.05 ? "±0.0" : String(format: "%+.1f", offset)
        return isClipped ? String(localized: "\(text)以上") : text
    }

    /// ゾーンシステムのゾーン（0〜X）。ゾーン V が 18% グレー
    var zoneText: String {
        if isClipped { return String(localized: "白飛び") }
        if isCrushed { return String(localized: "黒つぶれ") }
        let numerals = ["0", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
        let zone = min(max(Int((5 + offset).rounded()), 0), 10)
        return String(localized: "ゾーン \(numerals[zone])")
    }
}

/// 露出値の段階とラベル
enum ExposureScale {
    /// 1/3 段刻みのシャッタースピード（秒）
    static let shutterStops: [Double] = [
        1.0 / 8000, 1.0 / 6400, 1.0 / 5000, 1.0 / 4000, 1.0 / 3200, 1.0 / 2500,
        1.0 / 2000, 1.0 / 1600, 1.0 / 1250, 1.0 / 1000, 1.0 / 800, 1.0 / 640,
        1.0 / 500, 1.0 / 400, 1.0 / 320, 1.0 / 250, 1.0 / 200, 1.0 / 160,
        1.0 / 125, 1.0 / 100, 1.0 / 80, 1.0 / 60, 1.0 / 50, 1.0 / 40,
        1.0 / 30, 1.0 / 25, 1.0 / 20, 1.0 / 15, 1.0 / 13, 1.0 / 10,
        1.0 / 8, 1.0 / 6, 1.0 / 5, 1.0 / 4, 0.3, 0.4, 0.5, 0.6, 0.8, 1.0,
    ]

    /// 1/3 段刻みの ISO
    static let isoStops: [Float] = [
        25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640,
        800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800,
    ]

    /// カメラの範囲に収まる段階だけを返す（両端はカメラの限界値を足す）
    static func shutterStops(in caps: DeviceCapabilities) -> [Double] {
        stops(shutterStops, min: caps.minShutter, max: caps.maxShutter)
    }

    static func isoStops(in caps: DeviceCapabilities) -> [Float] {
        stops(isoStops, min: caps.minISO, max: caps.maxISO)
    }

    private static func stops<T: BinaryFloatingPoint>(_ all: [T], min: T, max: T) -> [T] {
        var list = all.filter { $0 >= min * 0.98 && $0 <= max * 1.02 }
        if let first = list.first, first > min * 1.05 { list.insert(min, at: 0) }
        if let last = list.last, last < max * 0.95 { list.append(max) }
        if list.isEmpty { list = [min, max] }
        return list
    }

    /// 値に最も近い段階の位置（対数で比べる）
    static func nearestIndex<T: BinaryFloatingPoint>(of value: T, in list: [T]) -> Int {
        guard value > 0, !list.isEmpty else { return 0 }
        let target = log2(Double(value))
        var best = 0
        var bestDistance = Double.infinity
        for (i, v) in list.enumerated() {
            let d = abs(log2(Double(v)) - target)
            if d < bestDistance { bestDistance = d; best = i }
        }
        return best
    }

    static func shutterLabel(_ seconds: Double) -> String {
        guard seconds > 0, seconds.isFinite else { return "--" }
        if seconds >= 0.3 {
            let r = (seconds * 10).rounded() / 10
            return r == r.rounded() ? "\(Int(r))\"" : String(format: "%.1f\"", r)
        }
        let denom = 1 / seconds
        let nice = denom >= 100 ? (denom / 10).rounded() * 10 : denom.rounded()
        return "1/\(Int(nice))"
    }
}
