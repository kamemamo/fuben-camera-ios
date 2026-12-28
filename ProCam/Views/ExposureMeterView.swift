import SwiftUI

/// 適正からのずれ（EV）を、言葉・数字・色にする
private struct ExposureLevel {
    /// 目盛りの端（EV）
    static let span: Double = 3

    let value: Double

    init(offset: Float) { value = offset.isFinite ? Double(offset) : 0 }

    /// 1/3 段に丸めた値で「適正」「明るい」「暗い」を決める
    var isCorrect: Bool { abs(value) < 1.0 / 6 }
    var isOver: Bool { abs(value) > Self.span }

    var color: Color {
        if isCorrect { return .green }
        return isOver ? .red : .yellow
    }

    var valueText: String {
        isCorrect ? "±0.0" : String(format: "%+.1f", value)
    }

    /// 読み上げに使う言葉（画面では、バーの向きと色で見分ける）
    var stateText: String {
        if isCorrect { return String(localized: "適正") }
        return value > 0 ? String(localized: "明るい") : String(localized: "暗い")
    }
}

/// 一眼レフのファインダーにあるような露出計（−3〜+3 EV）。
/// 適正からのずれの数字は、バーの中の、塗っていない側に出す
struct ExposureMeterView: View {
    /// 適正からのずれ（EV）。正なら明るすぎ
    let offset: Float
    /// 測り方（押すと次の測り方に切り替える）
    var mode: MeterMode = .centerWeighted
    var onModeTap: () -> Void = {}
    /// 幅の狭い場所（横向き画面のプレビューの横）用に、ボタンを上・バーを下に並べる
    var compact = false
    /// バーと目盛りを合わせた高さ（40 以上）。高くしたぶんだけ、バーと数字が大きくなる
    var meterHeight: CGFloat = 40

    /// バーの左右の余白。端の目盛りの数字と、範囲を超えたときの矢印が入る
    private static let barInset: CGFloat = 12

    private var level: ExposureLevel { ExposureLevel(offset: offset) }

    var body: some View {
        Group {
            if compact {
                VStack(alignment: .leading, spacing: 8) {
                    modeButton
                    meterBar
                        // 帯の内側の余白のぶん、左右にはみ出させて文字と端をそろえる
                        .padding(.horizontal, -8)
                }
            } else {
                HStack(spacing: 8) {
                    modeButton
                    meterBar
                }
                .padding(.horizontal, 14)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("露出計 \(mode.title) \(level.valueText) EV \(level.stateText)")
    }

    /// 押すたびに名前の長さが変わっても、大きさと位置が変わらないように幅を決めておく
    private var modeButton: some View {
        Button(action: onModeTap) {
            Text(mode.shortTitle)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .frame(width: 74, height: 34)
                .background(.white.opacity(0.18), in: .control)
                // 見た目より少し広く、押せるようにする
                .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("測り方 \(mode.title)。押すと切り替え")
    }

    private var meterBar: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .frame(height: meterHeight)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let span = ExposureLevel.span
        let level = level
        let value = level.value
        let inset = Self.barInset
        let width = size.width - inset * 2
        func x(_ v: Double) -> CGFloat { inset + CGFloat((v + span) / (span * 2)) * width }

        // 帯。適正なら全体を緑にして、ひと目でわかるようにする
        let trackTop: CGFloat = 3
        let trackHeight = size.height - 24
        let midY = trackTop + trackHeight / 2
        let track = Path(roundedRect: CGRect(x: inset, y: trackTop, width: width, height: trackHeight), cornerRadius: 4)
        context.fill(track, with: .color(level.isCorrect ? .green.opacity(0.28) : .white.opacity(0.14)))

        // 0 から現在値までを塗る
        if !level.isCorrect {
            let clamped = min(max(value, -span), span)
            let fillRect = CGRect(x: min(x(0), x(clamped)), y: trackTop,
                                  width: abs(x(clamped) - x(0)), height: trackHeight)
            context.fill(Path(roundedRect: fillRect, cornerRadius: 3), with: .color(level.color))
        }

        // 範囲を超えたら端に矢印
        if level.isOver {
            let direction: CGFloat = value > 0 ? 1 : -1
            let edge = value > 0 ? inset + width + 2 : inset - 2
            var arrow = Path()
            arrow.move(to: CGPoint(x: edge, y: midY - 8))
            arrow.addLine(to: CGPoint(x: edge + 9 * direction, y: midY))
            arrow.addLine(to: CGPoint(x: edge, y: midY + 8))
            arrow.closeSubpath()
            context.fill(arrow, with: .color(level.color))
        }

        // 数字：適正なら真ん中、ずれていれば塗っていない側の、0 の線のそば
        let number = Text(level.valueText)
            .font(.system(size: trackHeight * 0.75, weight: .bold, design: .monospaced))
            .foregroundStyle(level.color)
        if level.isCorrect {
            context.draw(number, at: CGPoint(x: x(0), y: midY))
        } else {
            context.draw(number, at: CGPoint(x: x(0) + (value > 0 ? -7 : 7), y: midY),
                         anchor: value > 0 ? .trailing : .leading)
            // 0（適正）の線を帯の上にも引く
            var center = Path()
            center.move(to: CGPoint(x: x(0), y: trackTop - 3))
            center.addLine(to: CGPoint(x: x(0), y: trackTop + trackHeight + 1))
            context.stroke(center, with: .color(.white), lineWidth: 2)
        }

        // 目盛り（1/3 段ごと、1 段ごとに長く）と数字
        let tickTop = trackTop + trackHeight + 2
        let steps = Int(span * 3)
        for i in -steps...steps {
            let v = Double(i) / 3
            let isMajor = i % 3 == 0
            var tick = Path()
            tick.move(to: CGPoint(x: x(v), y: tickTop))
            tick.addLine(to: CGPoint(x: x(v), y: tickTop + (isMajor ? 6 : 3)))
            context.stroke(tick, with: .color(.white.opacity(isMajor ? 0.9 : 0.45)),
                           lineWidth: i == 0 ? 2 : 1)
            if isMajor {
                let n = i / 3
                let label = n == 0 ? "0" : String(format: "%+d", n)
                context.draw(
                    Text(label)
                        .font(.system(size: 11, weight: n == 0 ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85)),
                    at: CGPoint(x: x(v), y: tickTop + 13)
                )
            }
        }
    }
}
