import SwiftUI
import CoreMotion

/// How the phone is tilted, for the passport's hologram (Serge, 2026-12-18:
/// the foil should move as you move the phone). Gyroscope and accelerometer
/// fused by Core Motion; values run from -1 to 1 around the way the phone
/// was held when the view opened, smoothed so the foil glides. Stays at 0
/// where there is no motion sensor (the simulator), and the foil then
/// drifts on its own.
@MainActor
@Observable
final class DeviceTilt {
    /// Left (-1) to right (1).
    private(set) var x: Double = 0
    /// Away (-1) to towards you (1).
    private(set) var y: Double = 0
    private(set) var isLive = false

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var basePitch: Double?

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1 / 60
        basePitch = nil
        isLive = true
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let roll = motion.attitude.roll
            let pitch = motion.attitude.pitch
            MainActor.assumeIsolated { self?.update(roll: roll, pitch: pitch) }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        isLive = false
        x = 0
        y = 0
    }

    private func update(roll: Double, pitch: Double) {
        let base = basePitch ?? pitch
        basePitch = base
        // About 35° of tilt reaches the edge; a light low-pass smooths it.
        let targetX = max(-1, min(1, roll / 0.6))
        let targetY = max(-1, min(1, (pitch - base) / 0.6))
        x += (targetX - x) * 0.2
        y += (targetY - y) * 0.2
    }
}
