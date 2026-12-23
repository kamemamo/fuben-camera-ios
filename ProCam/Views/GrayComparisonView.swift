import SwiftUI

/// 写った色と、同じ明るさのグレーを並べて比べる。
/// 白かグレーの物を写し、2 つの境目が見えなくなるまで WB とティントを回す練習に使う
struct GrayComparisonView: View {
    let sample: ColorSample?
    let colorSpace: Color.RGBColorSpace
    let onMatch: () -> Void

    var body: some View {
        VStack(spacing: 7) {
            chips
            if let message {
                Text(message)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 51)
            } else {
                CastBar(value: sample?.warmth, low: (String(localized: "青"), .blue), high: (String(localized: "黄"), .yellow))
                CastBar(value: sample?.magenta, low: (String(localized: "緑"), .green),
                        high: (String(localized: "マゼンタ"), Color(red: 1, green: 0.35, blue: 1)))
            }
            Button(action: onMatch) {
                Text("合わせる")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .disabled(!isUsable)
            .opacity(isUsable ? 1 : 0.4)
            .accessibilityHint("丸の所が白になるように、色温度とティントを決めます")
        }
        .padding(8)
        // 縦向きで、真ん中にあるレンズの切り替えの横に収まる幅
        .frame(width: 120)
        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        // パネルの上を押しても、比べる点が動かないようにする
        .onTapGesture {}
    }

    /// 境目で見比べられるように、すき間を空けずに並べる
    private var chips: some View {
        VStack(spacing: 3) {
            HStack(spacing: 0) {
                measuredColor
                grayColor
            }
            .frame(height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            HStack(spacing: 0) {
                Text("写った色").frame(maxWidth: .infinity)
                Text("グレー").frame(maxWidth: .infinity)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.8))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var measuredColor: Color {
        guard let c = sample?.average else { return .white.opacity(0.15) }
        return Color(colorSpace, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    private var grayColor: Color {
        guard let sample else { return .white.opacity(0.15) }
        return Color(colorSpace, white: Double(sample.gray))
    }

    private var isUsable: Bool {
        guard let sample else { return false }
        return !sample.isTooBright && !sample.isTooDark
    }

    /// 比べられないときの理由
    private var message: String? {
        guard let sample else { return nil }
        if sample.isTooBright { return String(localized: "明るすぎて\n比べられません") }
        if sample.isTooDark { return String(localized: "暗すぎて\n比べられません") }
        return nil
    }

    private var accessibilityText: String {
        guard let sample, isUsable else { return String(localized: "写った色とグレーの比較") }
        var parts: [String] = []
        if abs(sample.warmth) >= ColorSample.tolerance { parts.append(sample.warmth > 0 ? String(localized: "黄に寄り") : String(localized: "青に寄り")) }
        if abs(sample.magenta) >= ColorSample.tolerance {
            parts.append(sample.magenta > 0 ? String(localized: "マゼンタに寄り") : String(localized: "緑に寄り"))
        }
        let cast = parts.isEmpty ? String(localized: "偏りなし") : parts.formatted(.list(type: .and, width: .narrow))
        return String(localized: "写った色はグレーと比べて \(cast)")
    }
}

/// 色の偏りを左右の位置で出すバー。真ん中なら偏りなし（緑の印になる）
private struct CastBar: View {
    /// 偏り（段）。まだ測っていなければ nil
    let value: Float?
    let low: (name: String, color: Color)
    let high: (name: String, color: Color)

    /// バーの端にあたる偏り（段）
    private static let span: Float = 1

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { geometry in
                ZStack {
                    Capsule()
                        .fill(LinearGradient(colors: [low.color, .gray, high.color],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 4)
                        .opacity(0.8)
                    Rectangle().fill(.white.opacity(0.7)).frame(width: 1, height: 9)
                    if let value {
                        let ratio = CGFloat(min(max(value / Self.span, -1), 1))
                        Circle()
                            .fill(abs(value) < ColorSample.tolerance ? .green : .white)
                            .overlay(Circle().stroke(.black.opacity(0.5), lineWidth: 1))
                            .frame(width: 9, height: 9)
                            .offset(x: ratio * (geometry.size.width - 9) / 2)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .frame(height: 9)
            HStack {
                Text(low.name)
                Spacer()
                Text(high.name)
            }
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white.opacity(0.8))
        }
        .frame(height: 22)
        .accessibilityHidden(true)
    }
}

/// 色を比べる所の丸
struct ColorPointMarker: View {
    var body: some View {
        Circle()
            .stroke(.white, lineWidth: 2)
            .frame(width: 26, height: 26)
            .shadow(color: .black.opacity(0.7), radius: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
