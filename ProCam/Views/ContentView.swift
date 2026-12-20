import AVKit
import SwiftUI

struct ContentView: View {
    @StateObject private var model = CameraModel()
    @StateObject private var level = LevelMonitor()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.authState {
            case .unknown:
                ProgressView().tint(.white)
            case .denied:
                PermissionView()
            case .authorized, .unavailable:
                cameraScreen
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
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
        // 音量ボタンやカメラコントロールでシャッターを切る
        .onCameraCaptureEvent { event in
            if event.phase == .ended { model.capture() }
        }
    }

    private func updateLevel() {
        if model.showLevel { level.start() } else { level.stop() }
    }

    // MARK: - 画面全体

    private var cameraScreen: some View {
        VStack(spacing: 0) {
            topBar
                .frame(height: 48)
            previewArea
            Spacer(minLength: 0)
            modePicker
                .padding(.vertical, 10)
            bottomBar
                .padding(.bottom, 10)
        }
    }

    // MARK: - 上のバー

    private var topBar: some View {
        HStack {
            if model.mode == .multiLens {
                Text("HEIF・同時撮影")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.yellow, in: Capsule())
            } else {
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
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(model.captureFormat.needsRAW ? Color.yellow : Color.white.opacity(0.15),
                                    in: Capsule())
                }
                .accessibilityLabel("保存形式 \(model.captureFormat.title)")
            }

            Spacer()

            if model.capturesInFlight > 0 {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(0.8)
                    .accessibilityLabel("保存中")
            }

            Spacer()

            Menu {
                Toggle("グリッド", isOn: $model.showGrid)
                Toggle("水準器", isOn: $model.showLevel)
                Section("マニュアルモードで表示") {
                    Toggle("ヒストグラム", isOn: $model.showHistogram)
                    Toggle("ピーキング", isOn: $model.showPeaking)
                }
                Section("RAW") {
                    Toggle("ProRAW を優先", isOn: $model.preferProRAW)
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("表示の設定")
        }
        .padding(.horizontal, 16)
    }

    // MARK: - プレビュー

    private var previewArea: some View {
        ZStack {
            if model.authState == .authorized {
                CameraPreviewView(session: model.service.session) { layer in
                    model.attach(previewLayer: layer)
                }
            } else {
                UnavailablePlaceholder()
            }

            if let peaking = model.peakingImage {
                Image(decorative: peaking, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .allowsHitTesting(false)
            }
            if model.showGrid { GridOverlay() }
            if model.showLevel && !level.isFlat { LevelOverlay(angle: level.angle) }
            if let marker = model.focusMarker { FocusMarkerView(marker: marker) }

            Color.black
                .opacity(model.shutterBlink ? 1 : 0)
                .allowsHitTesting(false)
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { location in
            model.tapPreview(at: location)
        }
        .overlay(alignment: .topLeading) {
            if let histogram = model.histogram {
                HistogramOverlay(histogram: histogram)
                    .padding(10)
            }
        }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                Text(toast)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.7), in: Capsule())
                    .padding(.top, 12)
                    .padding(.horizontal, 20)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                lensSelector
                if model.isProMode {
                    ManualControlsView(model: model)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.isProMode)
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
                            .background(.black.opacity(0.5), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(lens.label)倍のレンズ")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(.black.opacity(0.25), in: Capsule())
            .animation(.easeOut(duration: 0.15), value: model.currentLensID)
        }
    }

    // MARK: - 下の操作

    private var modePicker: some View {
        HStack(spacing: 28) {
            modeButton("オート", mode: .auto)
            modeButton("マニュアル", mode: .manual)
            if model.multiLensCount >= 2 {
                modeButton(model.multiLensTitle, mode: .multiLens)
            }
        }
    }

    private func modeButton(_ title: String, mode: ShootingMode) -> some View {
        let selected = model.mode == mode
        return Button {
            model.setMode(mode)
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(selected ? .yellow : .white.opacity(0.75))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var bottomBar: some View {
        HStack {
            Button {
                model.openPhotos()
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
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("写真アプリを開く")

            Spacer()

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

            Spacer()

            Button {
                model.flipCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(model.authState != .authorized || model.mode == .multiLens)
            .opacity(model.mode == .multiLens ? 0.35 : 1)
            .accessibilityLabel("前後のカメラを切り替える")
        }
        .padding(.horizontal, 30)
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
            Text("設定アプリで ProCam のカメラを許可してください。")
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
