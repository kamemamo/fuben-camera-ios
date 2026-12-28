import SwiftUI

struct ContentView: View {
    @StateObject private var model = CameraModel()
    @StateObject private var level = LevelMonitor()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// 画面の安全領域（カメラの穴、丸い角、ホームバーを避けるための余白）
    @State private var safeArea = EdgeInsets()

    /// iPhone を横に持っているとき（縦方向が狭い）
    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        ZStack {
            Color.black
            switch model.authState {
            case .unknown:
                ProgressView().tint(.white)
            case .denied:
                PermissionView()
            case .authorized, .unavailable:
                cameraScreen
            }
        }
        // 円弧は画面の端まであるので、画面全体を安全領域の外まで広げ、余白は部品ごとに付ける
        .ignoresSafeArea()
        .background {
            Color.clear
                .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { safeArea = $0 }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        // 下の端の近くで円弧を回すので、ホームへ戻る操作を 2 回目のなぞりまで待たせる
        // （ホームバーを隠す指定と一緒に使うと効かないため、ホームバーは隠さない）
        .defersSystemGestures(on: .bottom)
        .fullScreenCover(isPresented: $model.showsPhotoViewer) {
            PhotoViewer(lastPhoto: model.lastPhoto, isSaving: model.capturesInFlight > 0,
                        message: model.toast)
        }
        .task { await model.start() }
        .onAppear { updateLevel() }
        .onChange(of: model.showLevel) { updateLevel() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                model.resume()
                updateLevel()
            case .background:
                model.pause()
                level.stop()
            default:
                break
            }
        }
    }

    private func updateLevel() {
        if model.showLevel { level.start() } else { level.stop() }
    }

    // MARK: - 画面全体

    /// 縦向き：上にバー、中央にプレビュー（3:4）、下に円弧のダイヤルとシャッター。
    /// 横向き：真ん中にプレビュー（4:3）、左右に円弧のダイヤルと操作。
    /// 並べ方だけを切り替え、プレビューは同じものを使い続ける
    /// （作り直すとカメラ映像のつなぎ直しが起きて、しばらく画面が黒くなる）。
    private var cameraScreen: some View {
        GeometryReader { geometry in
            let layout = isLandscape
                ? AnyLayout(ZStackLayout())
                : AnyLayout(VStackLayout(spacing: 0))
            layout {
                if !isLandscape {
                    portraitTopBar
                        .padding(.top, safeArea.top)
                }

                previewArea(aspectRatio: isLandscape ? 4.0 / 3.0 : 3.0 / 4.0)
                    // 写真に被るのはレンズの切り替えだけにする
                    .overlay(alignment: .bottom) {
                        lensSelector.padding(.bottom, 10)
                    }
                    .padding(.vertical, isLandscape ? 8 : 0)
                    .padding(.horizontal, isLandscape ? landscapeSideWidth : 0)
                    .padding(isLandscape ? safeArea : EdgeInsets())
                    .frame(maxWidth: .infinity, maxHeight: isLandscape ? .infinity : nil)
                    // 縦向きでは、先にプレビューの大きさを決めて、残りを操作パネルにする
                    .layoutPriority(isLandscape ? 0 : 1)

                ArcControlsView(model: model, isLandscape: isLandscape, safeArea: safeArea,
                                sideWidth: landscapeSideWidth) {
                    shutterButton
                } thumbnail: {
                    thumbnailButton
                } flip: {
                    flipButton
                } menus: {
                    HStack(spacing: 0) {
                        formatMenu
                        Spacer(minLength: 0)
                        savingIndicator
                        settingsMenu
                    }
                }
                .frame(minHeight: 200 + (isLandscape ? 0 : safeArea.bottom))
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    /// 横画面でプレビューの左右に最低限空ける幅（安全領域の内側）
    private let landscapeSideWidth: CGFloat = 122

    private var portraitTopBar: some View {
        HStack {
            formatMenu
            Spacer()
            savingIndicator
            Spacer()
            settingsMenu
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
    }

    // MARK: - 設定のボタン

    private var formatMenu: some View {
        Menu {
            Picker("保存形式", selection: $model.captureFormat) {
                ForEach(CaptureFormat.allCases) { format in
                    Text(format.title).tag(format)
                }
            }
        } label: {
            Text(model.captureFormat.title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(model.captureFormat.needsRAW ? .black : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(model.captureFormat.needsRAW ? Color.yellow : Color.white.opacity(0.15),
                            in: .control)
        }
        // 標準の見た目のままだと、新しい iOS が後ろに丸い下地を足し、プレビューの端で切れる
        .buttonStyle(.plain)
        .accessibilityLabel("保存形式 \(model.captureFormat.title)")
    }

    private var settingsMenu: some View {
        Menu {
            Toggle("グリッド", isOn: $model.showGrid)
            Toggle("水準器", isOn: $model.showLevel)
            Toggle("ヒストグラム", isOn: $model.showHistogram)
            Toggle("ピーキング", isOn: $model.showPeaking)
            Picker("ピントの合わせ方", selection: $model.focusAid) {
                ForEach(FocusAid.allCases) { aid in
                    Text(aid.title).tag(aid)
                }
            }
            .pickerStyle(.menu)
            Picker("測り方", selection: $model.meterMode) {
                ForEach(MeterMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            Section("画像処理") {
                Toggle("処理を最小にする（HDR 合成なし）", isOn: $model.minimalProcessing)
            }
            Section(model.minimalProcessing ? "RAW（処理を最小にするときは通常の RAW）" : "RAW") {
                Toggle("ProRAW を優先", isOn: $model.preferProRAW)
                    .disabled(model.minimalProcessing)
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("表示の設定")
    }

    @ViewBuilder
    private var savingIndicator: some View {
        if model.capturesInFlight > 0 {
            ProgressView()
                .tint(.white)
                .scaleEffect(0.8)
                .accessibilityLabel("保存中")
        }
    }

    // MARK: - プレビュー

    /// プレビューと、その上に重ねる表示。タップ位置がずれないよう、
    /// 縦横比で大きさを決めてからタップを受ける（外側の余白は呼び出し側で付ける）
    private func previewArea(aspectRatio: CGFloat) -> some View {
        ZStack {
            if model.authState == .authorized {
                CameraPreviewView(session: model.service.session) { layer in
                    model.attach(previewLayer: layer)
                }
            } else {
                UnavailablePlaceholder()
            }

            // レンズを切り替えるあいだは、直前の映像をぼかして残す
            if let snapshot = model.switchSnapshot {
                Image(decorative: snapshot, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 6)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if let peaking = model.peakingImage {
                Image(decorative: peaking, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .allowsHitTesting(false)
            }
            if model.showGrid { GridOverlay() }
            if model.showLevel && !level.isFlat {
                // 水準器の角度は縦向きの画面が基準なので、横画面では 90° 戻す
                LevelOverlay(angle: isLandscape ? level.angle - 90 : level.angle)
            }
            if let marker = model.focusMarker { FocusMarkerView(marker: marker) }
            if model.showsFocusAid {
                // ピントを合わせているあいだは、測光の点の代わりに、像のずれを見る枠を出す
                GeometryReader { geometry in
                    let size = geometry.size
                    FocusAidView(aid: model.focusAid, width: FocusAidGeometry.width(in: size),
                                 patchSize: FocusAidGeometry.patchSize(in: size),
                                 lensPosition: model.currentLensPosition, target: model.focusTarget,
                                 isMeasuring: model.isMeasuringFocus, isAligned: model.isFocusAligned,
                                 feed: model.focusAidFeed)
                        .position(x: model.focusAidPoint.x * size.width, y: model.focusAidPoint.y * size.height)
                }
            } else if let point = model.displayedColorPoint {
                // 色を合わせているあいだは、測光の点の代わりに、色を比べる点を出す
                GeometryReader { geometry in
                    ColorPointMarker()
                        .position(x: point.x * geometry.size.width, y: point.y * geometry.size.height)
                }
            } else if let point = model.displayedMeterPoint {
                GeometryReader { geometry in
                    SpotMeterMarker(reading: model.pointReading,
                                    canClear: model.meterPoint != nil,
                                    onClear: model.clearMeterPoint)
                        .position(x: point.x * geometry.size.width, y: point.y * geometry.size.height)
                }
            }

            Color.black
                .opacity(model.shutterBlink ? 1 : 0)
                .allowsHitTesting(false)
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .clipped()
        .contentShape(Rectangle())
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.previewSizeChanged(to: $0) }
        .onTapGesture { location in
            model.tapPreview(at: location)
        }
        .overlay(alignment: .topLeading) {
            if let histogram = model.histogram {
                HistogramOverlay(histogram: histogram)
                    .padding(10)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.displayedColorPoint != nil {
                GrayComparisonView(sample: model.colorSample, colorSpace: model.previewColorSpace,
                                   onMatch: model.matchWhitePoint)
                    .padding(.trailing, 6)
                    .padding(.bottom, 8)
            }
        }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                Text(toast)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.7), in: .control)
                    .padding(.top, 12)
                    .padding(.horizontal, 20)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.toast)
    }

    @ViewBuilder
    private var lensSelector: some View {
        if model.lenses.count > 1 {
            HStack(spacing: 6) {
                ForEach(model.lenses) { lens in
                    let selected = lens.id == model.currentLensID
                    Button {
                        model.selectLens(lens)
                    } label: {
                        Text(selected ? "\(lens.label)×" : lens.label)
                            .font(.system(size: selected ? 13 : 11, weight: .bold))
                            .foregroundStyle(selected ? .yellow : .white)
                            .frame(width: selected ? 40 : 32, height: selected ? 40 : 32)
                            .background(.black.opacity(0.5), in: .control)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(lens.label)倍のレンズ")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(.black.opacity(0.25), in: .control(padding: 4))
            .animation(.easeOut(duration: 0.15), value: model.currentLensID)
        }
    }

    // MARK: - 撮影のボタン

    private var thumbnailButton: some View {
        Button {
            model.showLastPhoto()
        } label: {
            Group {
                if let thumbnail = model.lastThumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.white.opacity(0.12)
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(.control)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.lastPhoto == nil ? "写真アプリを開く" : "撮った写真を見る")
    }

    private var shutterButton: some View {
        Button {
            model.capture()
        } label: {
            ZStack {
                Circle().stroke(.white, lineWidth: 4).frame(width: 76, height: 76)
                Circle().fill(.white).frame(width: 62, height: 62)
            }
        }
        .buttonStyle(ShutterButtonStyle())
        .disabled(model.authState != .authorized)
        .accessibilityLabel("シャッター")
    }

    private var flipButton: some View {
        Button {
            model.flipCamera()
        } label: {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.12), in: .control)
        }
        .buttonStyle(.plain)
        .disabled(model.authState != .authorized)
        .accessibilityLabel("前後のカメラを切り替える")
    }
}

private struct ShutterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// カメラが使えない環境（シミュレーターなど）で、プレビューの代わりに出す
private struct UnavailablePlaceholder: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 8) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 36))
                Text("カメラを使えません")
                    .font(.headline)
                Text("シミュレーターでは撮影できません。\n実機で起動してください。")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .foregroundStyle(.white)
        }
    }
}

/// カメラの使用が許可されていないとき
private struct PermissionView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.badge.ellipsis")
                .font(.system(size: 44))
            Text("カメラへのアクセスが必要です")
                .font(.headline)
            Text("設定アプリで「不便なカメラ」のカメラを許可してください。")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
            Button("設定を開く") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.yellow)
            .foregroundStyle(.black)
        }
        .foregroundStyle(.white)
        .padding(32)
    }
}
