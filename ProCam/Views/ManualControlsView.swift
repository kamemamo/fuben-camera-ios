import SwiftUI

/// マニュアルモードの操作パネル：項目を選んでダイヤルで動かす
struct ManualControlsView: View {
    @ObservedObject var model: CameraModel

    var body: some View {
        VStack(spacing: 4) {
            // ISO と SS を固定しているあいだは露出計を大きく出す
            if model.manual.isFullManualExposure {
                ExposureMeterView(offset: model.readout.meterOffset)
                    .padding(.vertical, 4)
                    .transition(.opacity)
            }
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
        .padding(.vertical, 6)
        .background(.black.opacity(0.55))
        .animation(.easeOut(duration: 0.18), value: model.selectedControl)
        .animation(.easeOut(duration: 0.18), value: model.manual.isFullManualExposure)
    }

    /// F 値と露出値（EV）。F 値・SS・ISO の関係を数字で確かめるための行
    private var exposureInfoRow: some View {
        HStack(spacing: 0) {
            infoItem(title: "F値（固定）",
                     value: model.capabilities.aperture > 0 ? String(format: "f/%.2g", model.capabilities.aperture) : "--")
            infoItem(title: "設定 EV",
                     value: model.settingsEV.map { String(format: "%.1f", $0) } ?? "--")
            infoItem(title: "被写体 EV",
                     value: model.sceneEV.map { String(format: "%.1f", $0) } ?? "--")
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
        let manual = model.isManual(control)
        let available = model.isAvailable(control)
        return Button {
            model.selectedControl = selected ? nil : control
        } label: {
            VStack(spacing: 2) {
                Text(control == .exposure && model.manual.isFullManualExposure ? "露出計" : control.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Text(model.valueText(for: control))
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(manual ? .yellow : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(selected ? Color.white.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.35)
        .padding(.horizontal, 2)
        .accessibilityLabel("\(control.title) \(model.valueText(for: control))")
    }

    @ViewBuilder
    private func dialRow(for control: ManualControl) -> some View {
        HStack(spacing: 10) {
            Button {
                model.resetToAuto(control)
            } label: {
                Text(control == .exposure ? "0" : "A")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 34, height: 34)
                    .foregroundStyle(model.isManual(control) ? .white : .black)
                    .background(model.isManual(control) ? Color.white.opacity(0.18) : .yellow, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(resetLabel(for: control))

            dial(for: control)
                .frame(height: 48)
        }
        .padding(.horizontal, 12)
    }

    private func resetLabel(for control: ManualControl) -> String {
        switch control {
        case .exposure: "露出補正を 0 に戻す"
        case .iso, .shutter: "ISO と SS を自動に戻す"
        default: "\(control.title) を自動に戻す"
        }
    }

    @ViewBuilder
    private func dial(for control: ManualControl) -> some View {
        let caps = model.capabilities
        switch control {
        case .exposure:
            if model.manual.isFullManualExposure {
                Text("手動露出中は露出補正は使えません（上の露出計を見て調整）")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity)
            } else {
                RulerDial(
                    value: Binding(get: { Double(model.manual.bias) },
                                   set: { model.setBias(Float($0)) }),
                    range: Double(max(-3, caps.minBias))...Double(min(3, caps.maxBias)),
                    tickInterval: 1.0 / 3, majorEvery: 3, snap: 1.0 / 3, tickSpacing: 16
                )
            }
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
