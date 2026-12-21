import SwiftUI

/// 操作パネル：項目を選んでダイヤルで動かす（自動はなく、すべて手動）
struct ManualControlsView: View {
    @ObservedObject var model: CameraModel
    /// 横向きの画面で、プレビューの横に縦長に置くとき
    var isSidePanel = false

    var body: some View {
        Group {
            if isSidePanel { sideLayout } else { bottomLayout }
        }
        .animation(.easeOut(duration: 0.18), value: model.selectedControl)
    }

    /// 縦向き：プレビューとシャッターのあいだに置く、詰めたパネル
    private var bottomLayout: some View {
        VStack(spacing: 2) {
            ExposureMeterView(offset: model.meterOffset, mode: model.meterMode, onModeTap: model.cycleMeterMode,
                              dense: true)
            exposureInfoRow
            if let control = model.selectedControl {
                dialRow(for: control)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(spacing: 0) {
                ForEach(ManualControl.allCases) { control in
                    chip(control)
                }
            }
        }
    }

    /// 横向き：プレビューの横に置く縦長のパネル
    private var sideLayout: some View {
        VStack(spacing: 10) {
            ExposureMeterView(offset: model.meterOffset, mode: model.meterMode, onModeTap: model.cycleMeterMode,
                              compact: true)
            VStack(spacing: 3) {
                sideInfoItem(title: "F値（固定）", value: apertureText)
                sideInfoItem(title: "設定 EV", value: settingsEVText)
                sideInfoItem(title: "被写体 EV", value: sceneEVText)
            }
            .padding(.horizontal, 6)
            .accessibilityElement(children: .combine)

            // 1 段目は露出、2 段目は色とピント
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    chip(.iso)
                    chip(.shutter)
                }
                HStack(spacing: 0) {
                    chip(.whiteBalance)
                    chip(.tint)
                    chip(.focus)
                }
            }
            if let control = model.selectedControl {
                dialRow(for: control)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
    }

    private func sideInfoItem(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
        }
    }

    private var apertureText: String {
        model.capabilities.aperture > 0 ? String(format: "f/%.2g", model.capabilities.aperture) : "--"
    }

    private var settingsEVText: String {
        model.settingsEV.map { String(format: "%.1f", $0) } ?? "--"
    }

    private var sceneEVText: String {
        model.sceneEV.map { String(format: "%.1f", $0) } ?? "--"
    }

    /// F 値と露出値（EV）。F 値・SS・ISO の関係を数字で確かめるための行
    private var exposureInfoRow: some View {
        HStack(spacing: 0) {
            infoItem(title: "F値（固定）", value: apertureText)
            infoItem(title: "設定 EV", value: settingsEVText)
            infoItem(title: "被写体 EV", value: sceneEVText)
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    private func infoItem(title: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity)
    }

    private func chip(_ control: ManualControl) -> some View {
        let selected = model.selectedControl == control
        let available = model.isAvailable(control)
        return Button {
            model.selectedControl = selected ? nil : control
            // 縦画面ではダイヤルの下に説明を出す場所がないので、選んだときに一度だけ知らせる
            if !selected, !isSidePanel, control.isColor || control == .focus {
                model.showToast(tapHint(for: control))
            }
        } label: {
            VStack(spacing: 2) {
                Text(control.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Text(model.valueText(for: control))
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: isSidePanel ? 40 : 36)
            .background(selected ? Color.white.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.35)
        .padding(.horizontal, 2)
        .accessibilityLabel("\(control.title) \(model.valueText(for: control))")
    }

    private func tapHint(for control: ManualControl) -> String {
        control.isColor
            ? "白かグレーの物をタップし、2 つの色がそろうまで回します"
            : "プレビューをタップすると、そこにピントを合わせます"
    }

    @ViewBuilder
    private func dialRow(for control: ManualControl) -> some View {
        VStack(spacing: 2) {
            dial(for: control)
                .frame(height: isSidePanel ? 48 : 40)
            if isSidePanel, control.isColor || control == .focus {
                Text(tapHint(for: control))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, isSidePanel ? 4 : 12)
    }

    @ViewBuilder
    private func dial(for control: ManualControl) -> some View {
        switch control {
        case .iso:
            let stops = model.isoStops
            RulerDial(
                value: Binding(get: { Double(ExposureScale.nearestIndex(of: model.currentISO, in: stops)) },
                               set: { model.setISO(stops[Int($0)]) }),
                range: 0...Double(stops.count - 1),
                tickInterval: 1, majorEvery: 3, snap: 1, tickSpacing: 16
            )
        case .shutter:
            let stops = model.shutterStops
            RulerDial(
                value: Binding(get: { Double(ExposureScale.nearestIndex(of: model.currentShutter, in: stops)) },
                               set: { model.setShutter(stops[Int($0)]) }),
                range: 0...Double(stops.count - 1),
                tickInterval: 1, majorEvery: 3, snap: 1, tickSpacing: 16
            )
        case .whiteBalance:
            RulerDial(
                value: Binding(get: { Double(model.currentTemperature) },
                               set: { model.setTemperature(Float($0)) }),
                range: 2500...9000,
                tickInterval: 100, majorEvery: 10, snap: 50, tickSpacing: 8
            )
        case .tint:
            // マイナスは緑、プラスはマゼンタに寄る。どちらへ回すかがわかるように目盛りに色を付ける
            RulerDial(
                value: Binding(get: { Double(model.manual.tint) },
                               set: { model.setTint(Float($0)) }),
                range: Double(CameraModel.tintRange.lowerBound)...Double(CameraModel.tintRange.upperBound),
                tickInterval: 5, majorEvery: 10, snap: 1, tickSpacing: 10,
                tickColor: { $0 < -0.5 ? .green : $0 > 0.5 ? Color(red: 1, green: 0.35, blue: 1) : .white }
            )
        case .focus:
            RulerDial(
                value: Binding(get: { Double(model.currentLensPosition) },
                               set: { model.setLensPosition(Float($0)) }),
                range: 0...1,
                tickInterval: 0.02, majorEvery: 5, tickSpacing: 8
            )
        }
    }
}
