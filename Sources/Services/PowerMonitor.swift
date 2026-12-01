import Foundation
import IOKit.ps

/// Tells us when we switch between battery and AC, so the robot can animate
/// at a lower frame rate on battery (or in Low Power Mode).
@MainActor
final class PowerMonitor {
    private(set) var isOnBattery = false
    var onChange: (() -> Void)?

    private var source: CFRunLoopSource?
    private var lowPowerObserver: NSObjectProtocol?

    init() {
        isOnBattery = Self.readIsOnBattery()

        // IOKit calls a plain C function, so we pass `self` through the context pointer.
        // PowerMonitor lives for the whole app lifetime, so an unretained pointer is safe.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            source = src
        }

        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        let now = Self.readIsOnBattery()
        guard now != isOnBattery else { return }
        isOnBattery = now
        Log.timer.info("power source changed, onBattery=\(now)")
        onChange?()
    }

    private static func readIsOnBattery() -> Bool {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else {
            return false
        }
        return (type as String) == kIOPSBatteryPowerValue
    }
}
