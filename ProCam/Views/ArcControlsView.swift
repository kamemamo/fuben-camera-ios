import SwiftUI

/// 操作の組。左右の円弧に、1 組の項目を割り当てる
enum ControlGroup: String, CaseIterable, Identifiable {
    case exposure, color, focus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: String(localized: "露出")
        case .color: String(localized: "色")
        case .focus: String(localized: "ピント")
        }
    }

    /// 横画面の細い列に出す名前（英語の「Exposure」が収まらないので短くする）
    var shortTitle: String {
        switch self {
        case .exposure: String(localized: "露出（短い表示）", defaultValue: "露出")
        case .color, .focus: title
        }
    }

    /// 選んでいる項目が入っている組（何も選んでいなければ露出）
    init(containing control: ManualControl?) {
        switch control {
        case .whiteBalance, .tint: self = .color
        case .focus: self = .focus
        case .iso, .shutter, nil: self = .exposure
        }
    }

    /// 組を選んだときに、選んだことにする項目（タップの働きがこれで決まる）
    var primaryControl: ManualControl {
        switch self {
        case .exposure: .shutter
        case .color: .whiteBalance
        case .focus: .focus
        }
    }

    /// 組を選んだときに一度だけ出す説明
    func hint(focusAid: FocusAid) -> String? {
        switch self {
        case .exposure: nil
        case .color: String(localized: "白かグレーの物をタップし、2 つの色がそろうまで回します")
        case .focus:
            switch focusAid {
            case .none: String(localized: "プレビューをタップすると、そこにピントを合わせます")
            case .doubleImage: String(localized: "合わせたい所をタップし、二重の像が重なるまで回します")
            case .split: String(localized: "合わせたい所をタップし、上下の像がつながるまで回します")
            }
        }
    }
}

/// 操作パネル：左右の下の角に円弧のダイヤルを置く。
/// 縦画面ではプレビューの下に、真ん中をシャッターにして置く（画面の下の端まで広げる）。
/// 横画面では画面全体に重ね、プレビューの左右の空いた所だけを使う
struct ArcControlsView<Shutter: View, Thumbnail: View, Flip: View, Menus: View>: View {
    @ObservedObject var model: CameraModel
    let isLandscape: Bool
    /// 画面の安全領域（横画面で、カメラの穴や丸い角を避けるのに使う）
    let safeArea: EdgeInsets
    /// 横画面でプレビューの左右に最低限空ける幅（安全領域の内側）
    let sideWidth: CGFloat
    @ViewBuilder let shutter: Shutter
    @ViewBuilder let thumbnail: Thumbnail
    @ViewBuilder let flip: Flip
    /// 横画面で右上に出す、保存形式と設定のボタン
    @ViewBuilder let menus: Menus

    /// 縦画面で、円弧より上（露出計・切り替え・値）に使う高さ
    private let headerHeight: CGFloat = 100

    private var group: ControlGroup { ControlGroup(containing: model.selectedControl) }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let radius = radius(in: size)
            let spots = spots(in: size, radius: radius)
            ZStack {
                if isLandscape {
                    landscapeColumns(size: size, radius: radius)
                } else {
                    portraitHeader(size: size, radius: radius, infoY: spots.infoY)
                    shutter
                        .scaleEffect(spots.shutterScale)
                        .position(x: size.width / 2, y: spots.shutterY)
                }

                HStack(alignment: .bottom, spacing: 0) {
                    dial(.left, radius: radius)
                    Spacer(minLength: 0)
                    dial(.right, radius: radius)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

                thumbnail
                    .scaleEffect(spots.sideScale)
                    .position(x: spots.sideInset, y: spots.sideY)
                flip
                    .scaleEffect(spots.sideScale)
                    .position(x: size.width - spots.sideInset, y: spots.sideY)
            }
        }
    }

    private func radius(in size: CGSize) -> CGFloat {
        isLandscape
            ? size.height * 0.34
            : max(min(size.width * 0.36, size.height - headerHeight), 100)
    }

    // MARK: - 並べ方

    /// シャッター・露出の数字・左右の小さいボタンの置き場所
    private struct Spots {
        var shutterY: CGFloat
        var shutterScale: CGFloat = 1
        var infoY: CGFloat
        /// 小さいボタンの中心の、画面の左右の端からの距離
        var sideInset: CGFloat
        var sideY: CGFloat
        var sideScale: CGFloat = 1
    }

    private func spots(in size: CGSize, radius: CGFloat) -> Spots {
        let height = size.height
        // ふだんの位置。小さいボタンは円弧の内側の、角の丸い画面で欠けない所に置く
        let regular = Spots(shutterY: height - 72, infoY: height - radius, sideInset: 39, sideY: height - 42)
        // 円弧がこれより小さいと、シャッターと数字が重なる（ホームボタンのある iPhone や、画面表示の拡大）
        guard !isLandscape, radius < 130 else { return regular }

        // シャッターを少し小さくして下げ、数字はそのすぐ上に置く
        let shutterSize: CGFloat = 64
        let shutterY = height - max(shutterSize / 2 + 4, safeArea.bottom + shutterSize / 2 + 2)
        let infoHeight: CGFloat = 48
        var spots = regular
        spots.shutterY = shutterY
        spots.shutterScale = shutterSize / 80
        spots.infoY = min(regular.infoY, shutterY - shutterSize / 2 - 8 - infoHeight / 2)

        // 小さいボタンは、円弧の内側か、円弧とシャッターのあいだの、大きく置けるほうへ
        let inner = radius - ArcDial.bandWidth
        let insideScale = min(inner / 84, 1)
        let rise = height - shutterY
        let dialEdge = max(radius * radius - rise * rise, 0).squareRoot()
        let gap = size.width / 2 - shutterSize / 2 - dialEdge
        let betweenScale = min((gap - 4) / 40, 1)
        if betweenScale > insideScale {
            spots.sideScale = betweenScale
            spots.sideInset = dialEdge + gap / 2
            spots.sideY = shutterY
        } else {
            spots.sideScale = insideScale
            spots.sideInset = regular.sideInset * insideScale
            spots.sideY = height - 42 * insideScale
        }
        return spots
    }

    private func portraitHeader(size: CGSize, radius: CGFloat, infoY: CGFloat) -> some View {
        // 幅の狭い画面（画面表示の拡大）では、真ん中の数字に触れないように縮める
        let labelScale = min(size.width / 375, 1)
        // 円弧の上に余裕のある画面では、そのぶんバーを太くし、段の間隔を広げる
        let roomy = min(max(size.height - radius - headerHeight, 0), 8)
        return ZStack {
            VStack(spacing: 2 + roomy / 2) {
                ExposureMeterView(offset: model.meterOffset, mode: model.meterMode,
                                  onModeTap: model.cycleMeterMode, meterHeight: 40 + roomy / 2)
                    .padding(.top, 4)
                groupPicker
                Spacer(minLength: 0)
            }
            exposureInfo
                .frame(width: min(130, size.width * 0.36))
                .position(x: size.width / 2, y: infoY)
            HStack {
                valueLabel(.left)
                    .scaleEffect(labelScale, anchor: .leading)
                Spacer()
                valueLabel(.right)
                    .scaleEffect(labelScale, anchor: .trailing)
            }
            .padding(.horizontal, 14)
            .position(x: size.width / 2, y: size.height - radius - 13)
        }
    }

    private func landscapeColumns(size: CGSize, radius: CGFloat) -> some View {
        // プレビューの実際の幅から、左右に残る幅を出す（ContentView の並べ方と同じ計算）
        let previewHeight = size.height - safeArea.top - safeArea.bottom - 16
        let safeWidth = size.width - safeArea.leading - safeArea.trailing
        let previewWidth = min(previewHeight * 4 / 3, safeWidth - sideWidth * 2)
        let width = (safeWidth - previewWidth) / 2 - 10
        let height = max(size.height - radius - 14, 0)

        return HStack(spacing: 0) {
            // 左：いまの明るさ、何を動かすか
            VStack(alignment: .leading, spacing: 12) {
                ExposureMeterView(offset: model.meterOffset, mode: model.meterMode,
                                  onModeTap: model.cycleMeterMode, compact: true, meterHeight: 44)
                groupPicker
                Spacer(minLength: 0)
                valueLabel(.left)
            }
            .frame(width: width, height: height, alignment: .leading)
            Spacer(minLength: 0)
            // 右：保存形式と設定、露出の数字、シャッター
            VStack(alignment: .trailing, spacing: 6) {
                menus
                exposureInfo
                Spacer(minLength: 0)
                shutter
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                valueLabel(.right)
            }
            .frame(width: width, height: height)
        }
        // 安全領域のない画面（ホームボタンのある iPhone）でも、文字が画面の端で切れないようにする
        .padding(.leading, max(safeArea.leading, 6))
        .padding(.trailing, max(safeArea.trailing, 6))
        .padding(.top, 10)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: - 切り替えと数字

    private var groupPicker: some View {
        HStack(spacing: isLandscape ? 0 : 6) {
            ForEach(ControlGroup.allCases) { item in
                let selected = item == group
                Button {
                    guard !selected else { return }
                    model.selectedControl = item.primaryControl
                    if let hint = item.hint(focusAid: model.focusAid) { model.showToast(hint) }
                } label: {
                    Text(isLandscape ? item.shortTitle : item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? .yellow : .white.opacity(0.75))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(maxWidth: isLandscape ? .infinity : 72, minHeight: isLandscape ? 30 : 26)
                        .background(selected ? Color.white.opacity(0.18) : .clear, in: .control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    /// F 値と露出値（EV）。F 値・SS・ISO の関係を数字で確かめるため
    private var exposureInfo: some View {
        VStack(spacing: 1) {
            infoLine(String(localized: "F値（固定）"), model.capabilities.aperture > 0
                ? String(format: "f/%.2g", model.capabilities.aperture) : "--")
            infoLine(String(localized: "設定 EV"), model.settingsEV.map { String(format: "%.1f", $0) } ?? "--")
            infoLine(String(localized: "被写体 EV"), model.sceneEV.map { String(format: "%.1f", $0) } ?? "--")
        }
        .accessibilityElement(children: .combine)
    }

    private func infoLine(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
    }

    // MARK: - 円弧のダイヤル

    /// 左右の輪に割り当てる項目。ピントは同じ値を、左で大まかに、右で細かく動かす
    private func control(at corner: ArcDial.Corner) -> ManualControl {
        switch group {
        case .exposure: corner == .left ? .shutter : .iso
        case .color: corner == .left ? .tint : .whiteBalance
        case .focus: .focus
        }
    }

    private func dial(_ corner: ArcDial.Corner, radius: CGFloat) -> some View {
        let control = control(at: corner)
        let available = model.isAvailable(control)
        let dial = switch control {
        case .shutter: shutterDial(corner, radius: radius)
        case .iso: isoDial(corner, radius: radius)
        case .whiteBalance: temperatureDial(corner, radius: radius)
        case .tint: tintDial(corner, radius: radius)
        case .focus: focusDial(corner, radius: radius)
        }
        return dial
            // 組を切り替えたら、なぞりかけの値を持ち越さない
            .id(control)
            .disabled(!available)
            .opacity(available ? 1 : 0.35)
    }

    /// 輪のそばに出す、項目名といまの値
    private func valueLabel(_ corner: ArcDial.Corner) -> some View {
        let control = control(at: corner)
        let title = control == .focus ? (corner == .left ? String(localized: "大まかに") : String(localized: "細かく")) : control.title
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text(model.valueText(for: control))
                .font(.system(size: 20, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .fixedSize()
        .opacity(model.isAvailable(control) ? 1 : 0.35)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 1 段ごとの値にだけ数字を付ける。本物のカメラのダイヤルと同じく、SS の「1/」は省く
    private func shutterDial(_ corner: ArcDial.Corner, radius: CGFloat) -> ArcDial {
        let stops = model.shutterStops
        return ArcDial(
            corner: corner, radius: radius, title: "SS", valueText: model.valueText(for: .shutter),
            value: Binding(get: { Double(ExposureScale.nearestIndex(of: model.currentShutter, in: stops)) },
                           set: { model.setShutter(stops[Int($0)]) }),
            range: 0...Double(stops.count - 1), tickInterval: 1, degreesPerTick: 7, snap: 1,
            label: { i, _ in
                guard stops.indices.contains(i), let index = ExposureScale.shutterStops.firstIndex(of: stops[i]),
                      index % 3 == 0 else { return nil }
                let seconds = stops[i]
                return seconds < 0.3 ? "\(Int((1 / seconds).rounded()))" : String(format: "%g″", seconds)
            }
        )
    }

    private func isoDial(_ corner: ArcDial.Corner, radius: CGFloat) -> ArcDial {
        let stops = model.isoStops
        return ArcDial(
            corner: corner, radius: radius, title: "ISO", valueText: model.valueText(for: .iso),
            value: Binding(get: { Double(ExposureScale.nearestIndex(of: model.currentISO, in: stops)) },
                           set: { model.setISO(stops[Int($0)]) }),
            range: 0...Double(stops.count - 1), tickInterval: 1, degreesPerTick: 7, snap: 1,
            label: { i, _ in
                guard stops.indices.contains(i), let index = ExposureScale.isoStops.firstIndex(of: stops[i]),
                      index % 3 == 0 else { return nil }
                return "\(Int(stops[i]))"
            }
        )
    }

    private func temperatureDial(_ corner: ArcDial.Corner, radius: CGFloat) -> ArcDial {
        ArcDial(
            corner: corner, radius: radius, title: "WB", valueText: model.valueText(for: .whiteBalance),
            value: Binding(get: { Double(model.currentTemperature) },
                           set: { model.setTemperature(Float($0)) }),
            range: 2500...9000, tickInterval: 100, degreesPerTick: 4.2, snap: 50,
            label: { i, v in i % 5 == 0 ? "\(Int(v))" : nil }
        )
    }

    /// マイナスは緑、プラスはマゼンタに寄る。どちらへ回すかがわかるように目盛りに色を付ける
    private func tintDial(_ corner: ArcDial.Corner, radius: CGFloat) -> ArcDial {
        let limits = CameraModel.tintRange
        return ArcDial(
            corner: corner, radius: radius, title: String(localized: "ティント"), valueText: model.valueText(for: .tint),
            value: Binding(get: { Double(model.manual.tint) },
                           set: { model.setTint(Float($0)) }),
            range: Double(limits.lowerBound)...Double(limits.upperBound),
            tickInterval: 5, degreesPerTick: 5, snap: 1,
            label: { _, v in Int(v) % 20 == 0 ? CameraModel.tintText(Float(v)) : nil },
            tickColor: { $0 < -0.5 ? .green : $0 > 0.5 ? Color(red: 1, green: 0.35, blue: 1) : .white }
        )
    }

    /// 左は全体を大まかに、右は 1/5 の速さで細かく動かす
    private func focusDial(_ corner: ArcDial.Corner, radius: CGFloat) -> ArcDial {
        let isCoarse = corner == .left
        return ArcDial(
            corner: corner, radius: radius, title: isCoarse ? String(localized: "ピント 大まかに") : String(localized: "ピント 細かく"),
            valueText: model.valueText(for: .focus),
            value: Binding(get: { Double(model.currentLensPosition) },
                           set: { model.setLensPosition(Float($0)) }),
            range: 0...1, tickInterval: isCoarse ? 0.02 : 0.005, degreesPerTick: isCoarse ? 3.6 : 4.5,
            label: { i, v in
                guard i % (isCoarse ? 5 : 4) == 0 else { return nil }
                if v < 0.001 { return String(localized: "近い") }
                if v > 0.999 { return String(localized: "遠い") }
                return String(format: isCoarse ? "%.1f" : "%.2f", v)
            }
        )
    }
}
