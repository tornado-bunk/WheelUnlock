import Foundation
import IOKit
import IOKit.usb
import Observation
import ServiceManagement

enum WheelState: Equatable {
    case disconnected
    case unlocking
    case connected(name: String, pid: UInt16)
    case error(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var title: String {
        switch self {
        case .disconnected: "No Wheel Detected"
        case .unlocking: "Unlocking Native Mode…"
        case .connected(let name, _): name
        case .error: "Unlock Failed"
        }
    }

    var subtitle: String {
        switch self {
        case .disconnected: "Plug in your Logitech G27 to unlock automatically"
        case .unlocking: "Switching 0xC294 → 0xC29B via USB Endpoint 0"
        case .connected(_, let pid): String(format: "Native Mode Active • PID 0x%04X", pid)
        case .error(let msg): msg
        }
    }

    var symbolName: String {
        switch self {
        case .disconnected: "steeringwheel"
        case .unlocking: "steeringwheel"
        case .connected: "steeringwheel"
        case .error: "steeringwheel.exclamationmark"
        }
    }
}

nonisolated enum LogitechProtocol {
    static let vendorID: UInt16 = 0x046D
    static let compatPID: UInt16 = 0xC294

    static let nativeWheels: [UInt16: String] = [
        0xC29B: "Logitech G27",
        0xC299: "Logitech G25",
        0xC29A: "Logitech Driving Force GT",
        0xC298: "Logitech Driving Force Pro",
    ]

    /// Linux hid-lg4ff `lg4ff_mode_switch_ext09_g27` sequence:
    /// 1) Revert mode upon USB reset
    /// 2) Switch to native G27 mode with USB detach/re-enumeration
    static let g27SwitchCmd1: [UInt8] = [0xF8, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x00]
    static let g27SwitchCmd2: [UInt8] = [0xF8, 0x09, 0x04, 0x01, 0x00, 0x00, 0x00]

    /// G25/G27 operating range command (`0xF8 0x81 <lo> <hi> 0 0 0`)
    static func rangeCommand(degrees: Int) -> [UInt8] {
        let clamped = max(40, min(900, degrees))
        return [
            0xF8, 0x81,
            UInt8(clamped & 0xFF),
            UInt8((clamped >> 8) & 0xFF),
            0x00, 0x00, 0x00,
        ]
    }
}

@Observable
final class WheelController {
    var state: WheelState = .disconnected
    var autoUnlock: Bool = true {
        didSet {
            UserDefaults.standard.set(autoUnlock, forKey: "autoUnlock")
            monitor.setAutoUnlock(autoUnlock)
        }
    }
    var rotationDegrees: Int = 900 {
        didSet {
            UserDefaults.standard.set(rotationDegrees, forKey: "rotationDegrees")
        }
    }
    var launchAtLogin: Bool = false

    static let rotationPresets = [200, 360, 540, 720, 900]

    private let monitor = USBWheelMonitor()

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "autoUnlock") != nil {
            autoUnlock = defaults.bool(forKey: "autoUnlock")
        }
        let savedRange = defaults.integer(forKey: "rotationDegrees")
        if savedRange >= 40 && savedRange <= 900 {
            rotationDegrees = savedRange
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)

        monitor.setAutoUnlock(autoUnlock)
        monitor.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handle(event)
            }
        }
        monitor.start()
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    func manualUnlock() {
        monitor.triggerManualUnlock()
    }

    func applyRotation(_ degrees: Int) {
        rotationDegrees = degrees
        guard case .connected(_, let pid) = state else { return }
        monitor.sendRotationRange(degrees, pid: pid)
    }

    private func handle(_ event: USBWheelEvent) {
        switch event {
        case .unlocking:
            state = .unlocking
        case .unlockSent:
            break
        case .connected(let name, let pid):
            state = .connected(name: name, pid: pid)
            monitor.sendRotationRange(rotationDegrees, pid: pid)
        case .rangeApplied:
            break
        case .disconnected:
            if case .unlocking = state {
                // Expected transient detach while switching 0xC294 -> 0xC29B
                return
            }
            state = .disconnected
        case .error(let msg):
            state = .error(msg)
        }
    }
}

// MARK: - Background IOKit USB Monitor (nonisolated, event-driven)

private enum USBWheelEvent: Sendable {
    case unlocking
    case unlockSent(Int32, Int32)
    case connected(name: String, pid: UInt16)
    case rangeApplied(Int, Int32)
    case disconnected
    case error(String)
}

private nonisolated final class USBWheelMonitor: @unchecked Sendable {
    var onEvent: (@Sendable (USBWheelEvent) -> Void)?

    private let queue = DispatchQueue(label: "dev.wheelunlock.usb", qos: .userInteractive)
    private var notifyPort: IONotificationPortRef?
    private var addedIter: io_iterator_t = 0
    private var removedIter: io_iterator_t = 0
    private var autoUnlockFlag: Bool = true
    private var lastUnlockAttempt: Date = .distantPast

    nonisolated init() {}

    nonisolated func setAutoUnlock(_ enabled: Bool) {
        queue.async { [self] in
            autoUnlockFlag = enabled
        }
    }

    nonisolated func start() {
        queue.async { [self] in
            setupNotifications()
        }
    }

    nonisolated func triggerManualUnlock() {
        queue.async { [self] in
            let r1 = LogitechProtocol.g27SwitchCmd1.withUnsafeBufferPointer {
                wu_send_hid_output_report_vid_pid(LogitechProtocol.vendorID, LogitechProtocol.compatPID, $0.baseAddress, UInt16($0.count))
            }
            let r2 = LogitechProtocol.g27SwitchCmd2.withUnsafeBufferPointer {
                wu_send_hid_output_report_vid_pid(LogitechProtocol.vendorID, LogitechProtocol.compatPID, $0.baseAddress, UInt16($0.count))
            }
            if r1 == kIOReturnNotFound {
                // Maybe already in native mode; rescan
                scanExistingNative()
            } else {
                onEvent?(.unlocking)
                onEvent?(.unlockSent(r1, r2))
            }
        }
    }

    nonisolated func sendRotationRange(_ degrees: Int, pid: UInt16) {
        queue.async { [self] in
            let cmd = LogitechProtocol.rangeCommand(degrees: degrees)
            let kr = cmd.withUnsafeBufferPointer {
                wu_send_hid_output_report_vid_pid(LogitechProtocol.vendorID, pid, $0.baseAddress, UInt16($0.count))
            }
            onEvent?(.rangeApplied(degrees, kr))
        }
    }

    private nonisolated func setupNotifications() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            onEvent?(.error("Failed to create IOKit notification port"))
            return
        }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, queue)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        if let matchAdded = makeLogitechMatchingDict() {
            let kr = IOServiceAddMatchingNotification(
                port,
                kIOMatchedNotification,
                matchAdded,
                { refcon, iterator in
                    guard let refcon else { return }
                    let monitor = Unmanaged<USBWheelMonitor>.fromOpaque(refcon).takeUnretainedValue()
                    monitor.handleAdded(iterator: iterator)
                },
                selfPtr,
                &addedIter
            )
            if kr == KERN_SUCCESS {
                handleAdded(iterator: addedIter)
            }
        }

        if let matchRemoved = makeLogitechMatchingDict() {
            let kr = IOServiceAddMatchingNotification(
                port,
                kIOTerminatedNotification,
                matchRemoved,
                { refcon, iterator in
                    guard let refcon else { return }
                    let monitor = Unmanaged<USBWheelMonitor>.fromOpaque(refcon).takeUnretainedValue()
                    monitor.handleRemoved(iterator: iterator)
                },
                selfPtr,
                &removedIter
            )
            if kr == KERN_SUCCESS {
                drain(iterator: removedIter)
            }
        }
    }

    private nonisolated func makeLogitechMatchingDict() -> CFMutableDictionary? {
        guard let dict = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary? else {
            return nil
        }
        dict[kIOPropertyMatchKey] = [
            kUSBVendorID: NSNumber(value: LogitechProtocol.vendorID),
        ]
        return dict as CFMutableDictionary
    }

    private nonisolated func handleAdded(iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let pid = readProductID(service: service) else { continue }

            if let name = LogitechProtocol.nativeWheels[pid] {
                onEvent?(.connected(name: name, pid: pid))
            } else if pid == LogitechProtocol.compatPID && autoUnlockFlag {
                let now = Date()
                // Throttle slightly if macOS re-enumerates mid-switch
                if now.timeIntervalSince(lastUnlockAttempt) < 0.08 {
                    continue
                }
                lastUnlockAttempt = now
                onEvent?(.unlocking)
                let r1 = LogitechProtocol.g27SwitchCmd1.withUnsafeBufferPointer {
                    wu_send_hid_output_report(service, $0.baseAddress, UInt16($0.count))
                }
                let r2 = LogitechProtocol.g27SwitchCmd2.withUnsafeBufferPointer {
                    wu_send_hid_output_report(service, $0.baseAddress, UInt16($0.count))
                }
                onEvent?(.unlockSent(r1, r2))
            }
        }
    }

    private nonisolated func handleRemoved(iterator: io_iterator_t) {
        var nativeRemoved = false
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let pid = readProductID(service: service), LogitechProtocol.nativeWheels[pid] != nil {
                nativeRemoved = true
            }
        }
        if nativeRemoved {
            onEvent?(.disconnected)
        }
    }

    private nonisolated func scanExistingNative() {
        for (pid, name) in LogitechProtocol.nativeWheels {
            guard let dict = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary? else { continue }
            dict[kIOPropertyMatchKey] = [
                kUSBVendorID: NSNumber(value: LogitechProtocol.vendorID),
                kUSBProductID: NSNumber(value: pid),
            ]
            let svc = IOServiceGetMatchingService(kIOMainPortDefault, dict as CFMutableDictionary)
            if svc != 0 {
                IOObjectRelease(svc)
                onEvent?(.connected(name: name, pid: pid))
                return
            }
        }
        onEvent?(.disconnected)
    }

    private nonisolated func drain(iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
        }
    }

    private nonisolated func readProductID(service: io_service_t) -> UInt16? {
        guard let prop = IORegistryEntryCreateCFProperty(service, kUSBProductID as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
              let num = prop as? NSNumber else {
            return nil
        }
        return num.uint16Value
    }
}
