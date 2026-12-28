import SwiftUI

extension Shape where Self == RoundedRectangle {
    /// ボタンや短い知らせの下地。角の丸みをアプリ全体でそろえる（シャッターだけは丸のまま）
    static var control: RoundedRectangle { control() }

    /// ボタンを余白付きで囲む下地は、余白のぶん丸みを足すと、内側の角と平行に見える
    static func control(padding: CGFloat = 0) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: 7 + padding)
    }
}

/// 三分割のグリッド
struct GridOverlay: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for i in 1...2 {
                let x = size.width * CGFloat(i) / 3
                let y = size.height * CGFloat(i) / 3
                path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height))
                path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}

/// 水準器：基準の線と、実際の水平線を重ねて表示する
struct LevelOverlay: View {
    let angle: Double

    var body: some View {
        let nearest = (angle / 90).rounded() * 90
        let deviation = angle - nearest
        let isLevel = abs(deviation) < 0.6
        ZStack {
            HStack(spacing: 120) {
                Rectangle().frame(width: 22, height: 1.5)
                Rectangle().frame(width: 22, height: 1.5)
            }
            .foregroundStyle(isLevel ? .yellow : .white.opacity(0.7))
            .rotationEffect(.degrees(nearest))

            Rectangle()
                .frame(width: isLevel ? 164 : 110, height: 1.5)
                .foregroundStyle(isLevel ? .yellow : .white)
                .rotationEffect(.degrees(angle))
        }
        .animation(.easeOut(duration: 0.12), value: isLevel)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// RGB のヒストグラム
struct HistogramOverlay: View {
    let histogram: Histogram

    var body: some View {
        Canvas { context, size in
            context.blendMode = .plusLighter
            for (values, color) in [(histogram.red, Color.red), (histogram.green, .green), (histogram.blue, .blue)] {
                context.fill(area(values, in: size), with: .color(color.opacity(0.75)))
            }
        }
        .frame(width: 128, height: 64)
        .padding(4)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func area(_ values: [Float], in size: CGSize) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }
        let step = size.width / CGFloat(values.count - 1)
        path.move(to: CGPoint(x: 0, y: size.height))
        for (i, v) in values.enumerated() {
            path.addLine(to: CGPoint(x: CGFloat(i) * step, y: size.height * (1 - CGFloat(v))))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        return path
    }
}

/// タップした位置に出る枠
struct FocusMarkerView: View {
    let marker: FocusMarker
    @State private var appeared = false
    @State private var visible = true

    var body: some View {
        Rectangle().stroke(.yellow, lineWidth: 1.5).frame(width: 72, height: 72)
            .scaleEffect(appeared ? 1 : 1.35)
            .opacity(visible ? 1 : 0)
            .position(marker.point)
            .allowsHitTesting(false)
            .task(id: marker.id) {
                appeared = false
                visible = true
                withAnimation(.easeOut(duration: 0.2)) { appeared = true }
                try? await Task.sleep(for: .seconds(1.2))
                withAnimation(.easeIn(duration: 0.3)) { visible = false }
            }
    }
}

/// 明るさを測った点。18% グレーから何段明るいかと、ゾーンを出す。
/// 数字の札を押すと点を消す
struct SpotMeterMarker: View {
    let reading: MeterReading?
    let canClear: Bool
    let onClear: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Circle()
                .stroke(.white, lineWidth: 1.5)
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.6), radius: 1)
                .allowsHitTesting(false)
            Button(action: onClear) {
                VStack(spacing: 0) {
                    Text(reading?.offsetText ?? "--")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                    Text(reading?.zoneText ?? " ")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(color)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .disabled(!canClear)
            .accessibilityLabel("測った明るさ \(reading?.offsetText ?? "") \(reading?.zoneText ?? "")")
            .accessibilityHint(canClear ? "押すと測る点を消します" : "")
        }
        // 札のぶん下にずらして、丸がタップした所に来るようにする
        .offset(y: 22)
    }

    private var color: Color {
        guard let reading else { return .white }
        if reading.isClipped || reading.isCrushed { return .red }
        return .white
    }
}
