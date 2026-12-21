import SwiftUI

/// 左右になぞって値を変える目盛りのダイヤル
struct RulerDial: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// 目盛り 1 本あたりの値
    let tickInterval: Double
    /// 何本ごとに長い目盛りにするか
    var majorEvery = 5
    /// 値を丸める単位（nil なら連続）
    var snap: Double? = nil
    /// 目盛りの間隔（ポイント）
    var tickSpacing: CGFloat = 10
    /// 目盛りの色（値ごと）
    var tickColor: (Double) -> Color = { _ in .white }
    /// なぞり始めたとき（自動 → 手動への切り替えに使う）
    var onBegin: () -> Void = {}

    @State private var dragStartValue: Double?

    private var pointsPerUnit: Double { Double(tickSpacing) / tickInterval }

    private var tickIndex: Int {
        Int(((value - range.lowerBound) / tickInterval).rounded())
    }

    var body: some View {
        Canvas { context, size in
            let mid = size.width / 2
            let halfSpan = Double(mid) / pointsPerUnit
            let low = max(range.lowerBound, value - halfSpan)
            let high = min(range.upperBound, value + halfSpan)
            var i = Int(((low - range.lowerBound) / tickInterval).rounded(.up))
            while true {
                let v = range.lowerBound + Double(i) * tickInterval
                if v > high + 1e-9 { break }
                let x = mid + CGFloat((v - value) * pointsPerUnit)
                let isMajor = i % majorEvery == 0
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height * (isMajor ? 0.2 : 0.42)))
                path.addLine(to: CGPoint(x: x, y: size.height * 0.8))
                context.stroke(path, with: .color(tickColor(v).opacity(isMajor ? 0.9 : 0.4)), lineWidth: 1)
                i += 1
            }
            var center = Path()
            center.move(to: CGPoint(x: mid, y: 0))
            center.addLine(to: CGPoint(x: mid, y: size.height))
            context.stroke(center, with: .color(.yellow), lineWidth: 2)
        }
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.18),
                .init(color: .black, location: 0.82),
                .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    if dragStartValue == nil {
                        onBegin()
                        dragStartValue = value
                    }
                    guard let start = dragStartValue else { return }
                    var next = start - Double(gesture.translation.width) / pointsPerUnit
                    if let snap { next = (next / snap).rounded() * snap }
                    next = min(max(next, range.lowerBound), range.upperBound)
                    if next != value { value = next }
                }
                .onEnded { _ in dragStartValue = nil }
        )
        .sensoryFeedback(.selection, trigger: tickIndex)
        .accessibilityRepresentation {
            Slider(value: $value, in: range)
        }
    }
}
