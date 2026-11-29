import Foundation
import IOKit.hid
import Observation

@Observable
final class WheelInputMonitor {
    /// -1.0 (full left) ... 0.0 (center) ... +1.0 (full right)
    var steering: Double = 0
    /// 0.0 (released) ... 1.0 (fully pressed)
    var gas: Double = 0
    var brake: Double = 0
    var clutch: Double = 0
    /// 0..7 = N, NE, E, SE, S, SW, W, NW; nil = centered
    var dpad: Int? = nil
    /// Active HID button numbers (1...23 on G27)
    var pressedButtons: Set<Int> = []
    var isActive: Bool = false

    private var manager: IOHIDManager?

    var currentGear: String {
        if pressedButtons.contains(13) { return "1" }
        if pressedButtons.contains(14) { return "2" }
        if pressedButtons.contains(15) { return "3" }
        if pressedButtons.contains(16) { return "4" }
        if pressedButtons.contains(17) { return "5" }
        if pressedButtons.contains(18) { return "6" }
        if pressedButtons.contains(23) { return "R" }
        return "N"
    }

    var dpadLabel: String {
        switch dpad {
        case 0: "↑"
        case 1: "↗"
        case 2: "→"
        case 3: "↘"
        case 4: "↓"
        case 5: "↙"
        case 6: "←"
        case 7: "↖"
        default: "•"
        }
    }

    func start(pid: UInt16) {
        stop()

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: Int(LogitechProtocol.vendorID),
            kIOHIDProductIDKey as String: Int(pid),
        ]
        IOHIDManagerSetDeviceMatching(mgr, match as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(
            mgr,
            { ctx, _, _, value in
                guard let ctx else { return }
                let monitor = Unmanaged<WheelInputMonitor>.fromOpaque(ctx).takeUnretainedValue()
                let element = IOHIDValueGetElement(value)
                let page = IOHIDElementGetUsagePage(element)
                let usage = IOHIDElementGetUsage(element)
                let intVal = IOHIDValueGetIntegerValue(value)
                let minVal = IOHIDElementGetLogicalMin(element)
                let maxVal = IOHIDElementGetLogicalMax(element)
                monitor.processInput(page: page, usage: usage, value: intVal, minVal: minVal, maxVal: maxVal)
            },
            context
        )

        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let kr = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        if kr == kIOReturnSuccess {
            manager = mgr
            isActive = true
        }
    }

    func stop() {
        if let mgr = manager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
        isActive = false
        steering = 0
        gas = 0
        brake = 0
        clutch = 0
        dpad = nil
        pressedButtons.removeAll()
    }

    private func processInput(page: UInt32, usage: UInt32, value: CFIndex, minVal: CFIndex, maxVal: CFIndex) {
        if page == 0x01 {
            // Generic Desktop (Axes + Hat Switch)
            let span = Double(max(1, maxVal - minVal))
            let norm = Double(value - minVal) / span
            switch usage {
            case 0x30: // Steering X (0..16383 -> -1...+1)
                steering = (norm * 2.0) - 1.0
            case 0x32: // Gas Z (inverted: 255 released, 0 pressed)
                gas = 1.0 - norm
            case 0x35: // Brake Rz (inverted: 255 released, 0 pressed)
                brake = 1.0 - norm
            case 0x31: // Clutch Y (inverted: 255 released, 0 pressed)
                clutch = 1.0 - norm
            case 0x39: // Hat switch (D-Pad: 0..7, 8 = center)
                dpad = (0...7).contains(value) ? Int(value) : nil
            default:
                break
            }
        } else if page == 0x09, usage >= 1, usage <= 24 {
            let btn = Int(usage)
            if value != 0 {
                pressedButtons.insert(btn)
            } else {
                pressedButtons.remove(btn)
            }
        }
    }
}
