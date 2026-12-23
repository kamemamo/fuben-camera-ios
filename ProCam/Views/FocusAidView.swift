import SwiftUI

/// ピントの合わせ方。昔のカメラのように、像のずれを見ながら自分で合わせる
enum FocusAid: String, CaseIterable, Identifiable, Sendable {
    /// 像を出さない（タップした所にピントが合う）
    case none
    /// レンジファインダーのように、二重の像を重ねる
    case doubleImage
    /// 一眼レフのスプリットのように、上下の半円の像をつなげる
    case split

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: String(localized: "タップで合わせる")
        case .doubleImage: String(localized: "二重像を重ねる")
        case .split: String(localized: "上下の像をつなぐ")
        }
    }
}

/// 像を出す枠の大きさと、像のずれの量
enum FocusAidGeometry {
    /// 枠の幅（プレビューの短い辺に対する割合）
    private static let widthRatio: CGFloat = 0.3
    /// ずれの上限（枠の幅に対する割合）
    private static let maxShift: CGFloat = 0.45
    /// レンズの位置が 1（いちばん近い所からいちばん遠い所まで）違うときのずれ（枠の幅に対する割合）
    private static let sensitivity: CGFloat = 3.5

    static func width(in preview: CGSize) -> CGFloat {
        min(preview.width, preview.height) * widthRatio
    }

    /// ずらしても端が欠けないように、枠の左右を広げた画像の大きさ
    static func patchSize(in preview: CGSize) -> CGSize {
        let width = width(in: preview)
        return CGSize(width: width * (1 + 2 * maxShift), height: width)
    }

    /// 画像を切り出す範囲（プレビューの左上 (0,0)〜右下 (1,1)）。端からはみ出すこともある
    static func patchRect(at point: CGPoint, in preview: CGSize) -> CGRect {
        let size = patchSize(in: preview)
        let width = size.width / preview.width
        let height = size.height / preview.height
        return CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
    }

    /// 枠がプレビューの外に出ない所まで、タップした点を内側に寄せる（割合の位置で返す）
    static func clampedPoint(_ location: CGPoint, in preview: CGSize) -> CGPoint {
        let half = width(in: preview) / 2 + 2
        return CGPoint(x: min(max(location.x, half), preview.width - half) / preview.width,
                       y: min(max(location.y, half), preview.height - half) / preview.height)
    }

    /// 像のずれ。レンズの位置と正解の差に比例し、大きくずれているときは枠からはみ出さないように抑える
    static func shift(lensPosition: Float, target: Float, width: CGFloat) -> CGFloat {
        let ratio = CGFloat(lensPosition - target) * sensitivity
        return width * maxShift * tanh(ratio / maxShift)
    }

    /// 像がそろったとみなすか（0.005 は右のダイヤルの 1 目盛り）。境目で何度も切り替わらないよう、いったん合ったら少し広い範囲まで合ったままにする
    static func isAligned(lensPosition: Float, target: Float, wasAligned: Bool) -> Bool {
        abs(lensPosition - target) <= (wasAligned ? 0.008 : 0.005)
    }
}

/// 枠の中に出す、プレビューから切り出した映像。
/// 1 秒に 30 回ほど変わるので、画面全体を描き直さないように CameraModel とは分ける
@MainActor
final class FocusAidFeed: ObservableObject {
    @Published var image: CGImage?
}

/// 合わせたい所に重ねる、二重像かスプリットの枠
struct FocusAidView: View {
    let aid: FocusAid
    let width: CGFloat
    let patchSize: CGSize
    let lensPosition: Float
    /// 測った正解の位置（まだタップしていなければ nil）
    let target: Float?
    let isMeasuring: Bool
    let isAligned: Bool
    @ObservedObject var feed: FocusAidFeed

    var body: some View {
        ZStack {
            if let target, let image = feed.image, !isMeasuring {
                let shift = FocusAidGeometry.shift(lensPosition: lensPosition, target: target, width: width)
                switch aid {
                case .none: EmptyView()
                case .doubleImage: doubleImage(image, shift: shift)
                case .split: splitImage(image, shift: shift)
                }
                outline(dashed: false)
            } else {
                // 水準器の線などと重なっても読めるように、少し暗くする
                frameShape.fill(.black.opacity(0.45))
                outline(dashed: true)
                if isMeasuring {
                    ProgressView().tint(.white)
                } else {
                    Text("合わせたい所をタップ")
                        .font(.system(size: 11, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 2)
                        .padding(.horizontal, 12)
                }
            }
        }
        .frame(width: width, height: width)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // 合った瞬間に 1 回だけ震える
        .sensoryFeedback(.impact(weight: .medium), trigger: isAligned) { _, aligned in aligned }
    }

    /// 同じ像をもう 1 枚、ずらして半分の濃さで重ねる
    private func doubleImage(_ image: CGImage, shift: CGFloat) -> some View {
        ZStack {
            picture(image)
            picture(image).offset(x: shift).opacity(0.5)
        }
        .frame(width: width, height: width)
        .clipShape(frameShape)
    }

    /// 上の半分と下の半分を、反対の向きに半分ずつずらす
    private func splitImage(_ image: CGImage, shift: CGFloat) -> some View {
        ZStack {
            VStack(spacing: 0) {
                picture(image)
                    .offset(x: shift / 2)
                    .frame(width: width, height: width / 2, alignment: .top)
                    .clipped()
                picture(image)
                    .offset(x: -shift / 2)
                    .frame(width: width, height: width / 2, alignment: .bottom)
                    .clipped()
            }
            Rectangle().fill(.black.opacity(0.4)).frame(width: width, height: 0.5)
        }
        .clipShape(frameShape)
    }

    private func picture(_ image: CGImage) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .frame(width: patchSize.width, height: patchSize.height)
    }

    /// レンジファインダーは横長の四角、スプリットは丸
    private var frameShape: AnyShape {
        aid == .split
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: 4).scale(x: 1, y: 0.68))
    }

    private func outline(dashed: Bool) -> some View {
        frameShape
            .stroke(isAligned ? Color.green : .white.opacity(0.85),
                    style: StrokeStyle(lineWidth: isAligned ? 2.5 : 1, dash: dashed ? [5, 4] : []))
            .shadow(color: .black.opacity(0.6), radius: 1)
    }
}
