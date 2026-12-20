import CoreMotion
import SwiftUI

/// 端末の傾きから、画面上での水平線の角度を求める
@MainActor
final class LevelMonitor: ObservableObject {
    /// 画面（縦向き固定）に対する水平線の角度（度、時計回りが正）
    @Published private(set) var angle: Double = 0
    /// 端末をほぼ水平に寝かせているとき（真上・真下を撮るとき）
    @Published private(set) var isFlat = false

    private let manager = CMMotionManager()
    private var gx: Double = 0
    private var gy: Double = -1

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let gravity = motion?.gravity else { return }
            MainActor.assumeIsolated {
                self?.update(gravity)
            }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    private func update(_ g: CMAcceleration) {
        // 細かな揺れを抑える
        let k = 0.25
        gx += (g.x - gx) * k
        gy += (g.y - gy) * k
        isFlat = abs(g.z) > 0.92
        angle = atan2(-gx, -gy) * 180 / .pi
    }
}
