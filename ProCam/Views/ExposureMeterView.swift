import SwiftUI

/// 一眼レフのファインダーにあるような露出計（−3〜+3 EV）
struct ExposureMeterView: View {
    /// 適正からのずれ（EV）。正なら明るすぎ
    let offset: Float
    /// 測り方（押すと次の測り方に切り替える）
    var mode: MeterMode = .centerWeighted
    var onModeTap: () -> Void = {}
    /// 幅の狭い場所（横向き画面のプレビューの横）用に、数字を上・バーを下に並べる
    var compact = false
    /// 高さを詰めた形（縦画面で、プレビューとシャッターのあいだに収めるとき）
    var dense = false

    private static let span: Double = 3

    private var value: Double { Double(offset).isFinite ? Double(offset) : 0 }

    /// 1/3 段に丸めた値で「適正」「明るい」「暗い」を決める
    private var isCorrect: Bool { abs(value) < 1.0 / 6 }
    private var isOver: Bool { abs(value) > Self.span }

    private var color: Color {
        if isCorrect { return .green }
        return isOver ? .red : .yellow
    }

    private var valueText: String {
        isCorrect ? "±0.0" : String(format: "%+.1f", value)
    }

    private var stateText: String {
        if isCorrect { return String(localized: "適正") }
        return value > 0 ? String(localized: "明るい") : String(localized: "暗い")
    }

    var body: some View {
        Group {
            if compact {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(stateText)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(color)
                        modeButton
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(valueText)
                            .font(.system(size: 22, weight: .bold, design: .monospaced))
                            .foregroundStyle(color)
                        Text("EV")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    meterBar
                        // 帯の内側の余白のぶん、左右にはみ出させて文字と端をそろえる
                        .padding(.horizontal, -8)
                }
            } else if dense {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(stateText)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(color)
                            modeButton
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(valueText)
                                .font(.system(size: 20, weight: .bold, design: .monospaced))
                                .foregroundStyle(color)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text("EV")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .frame(width: 104, alignment: .leading)
                    meterBar
                }
                .padding(.horizontal, 14)
            } else {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(stateText)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(color)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(valueText)
                                .font(.system(size: 24, weight: .bold, design: .monospaced))
                                .foregroundStyle(color)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text("EV")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        modeButton
                    }
                    .frame(width: 84, alignment: .leading)
                    meterBar
                }
                .padding(.horizontal, 14)
            }
        }
        .animation(.easeOut(duration: 0.12), value: offset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("露出計 \(mode.title) \(valueText) EV \(stateText)")
    }

    private var modeButton: some View {
        Button(action: onModeTap) {
            Text(mode.shortTitle)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.white.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("測り方 \(mode.title)。押すと切り替え")
    }

    private var meterBar: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .frame(height: dense ? 40 : 52)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let span = Self.span
        let inset: CGFloat = 12
        let width = size.width - inset * 2
        func x(_ v: Double) -> CGFloat { inset + CGFloat((v + span) / (span * 2)) * width }

        // 帯
        let short = size.height < 48
        let trackTop: CGFloat = short ? 3 : 6
        let trackHeight: CGFloat = short ? 12 : 16
        let track = Path(roundedRect: CGRect(x: inset, y: trackTop, width: width, height: trackHeight), cornerRadius: 4)
        context.fill(track, with: .color(.white.opacity(0.14)))

        // 0 から現在値までを塗る
        let clamped = min(max(value, -span), span)
        let fillRect = CGRect(x: min(x(0), x(clamped)), y: trackTop,
                              width: max(abs(x(clamped) - x(0)), 3), height: trackHeight)
        context.fill(Path(roundedRect: fillRect, cornerRadius: 3), with: .color(color))

        // 範囲を超えたら端に矢印
        if isOver {
            var arrow = Path()
            let midY = trackTop + trackHeight / 2
            if value > 0 {
                let edge = inset + width + 2
                arrow.move(to: CGPoint(x: edge, y: midY - 8))
                arrow.addLine(to: CGPoint(x: edge + 9, y: midY))
                arrow.addLine(to: CGPoint(x: edge, y: midY + 8))
            } else {
                let edge = inset - 2
                arrow.move(to: CGPoint(x: edge, y: midY - 8))
                arrow.addLine(to: CGPoint(x: edge - 9, y: midY))
                arrow.addLine(to: CGPoint(x: edge, y: midY + 8))
            }
            arrow.closeSubpath()
            context.fill(arrow, with: .color(.red))
        }

        // 目盛り（1/3 段ごと、1 段ごとに長く）と数字
        let tickTop = trackTop + trackHeight + 2
        let steps = Int(span * 3)
        for i in -steps...steps {
            let v = Double(i) / 3
            let isMajor = i % 3 == 0
            var tick = Path()
            tick.move(to: CGPoint(x: x(v), y: tickTop))
            tick.addLine(to: CGPoint(x: x(v), y: tickTop + (isMajor ? 8 : 4)))
            context.stroke(tick, with: .color(.white.opacity(isMajor ? 0.9 : 0.45)),
                           lineWidth: i == 0 ? 2 : 1)
            if isMajor {
                let n = i / 3
                let label = n == 0 ? "0" : String(format: "%+d", n)
                context.draw(
                    Text(label)
                        .font(.system(size: 11, weight: n == 0 ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85)),
                    at: CGPoint(x: x(v), y: tickTop + (short ? 15 : 18))
                )
            }
        }

        // 中央（適正）の線を帯の上にも引く
        var center = Path()
        center.move(to: CGPoint(x: x(0), y: trackTop - 3))
        center.addLine(to: CGPoint(x: x(0), y: trackTop + trackHeight + 1))
        context.stroke(center, with: .color(.white), lineWidth: 2)
    }
}
