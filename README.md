<p align="center">
  <img src="WheelUnlock/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="110" alt="WheelUnlock Logo" />
</p>

<h1 align="center">WheelUnlock</h1>

<p align="center">
  Native Apple Silicon macOS menu bar app (Liquid Glass) that fixes the <strong>Logitech G27</strong> USB disconnect loop on modern macOS and unlocks native mode (<code>0x046D:0xC29B</code>) with full <strong>900° rotation</strong> — with <strong>zero external dependencies</strong>.
</p>

<p align="center">
  <img src="screenshots/wheelunlock.png" width="320" alt="WheelUnlock Menu Bar Popover" />
  &nbsp;&nbsp;
  <img src="screenshots/tester.png" width="320" alt="WheelUnlock Live Input Tester" />
</p>

## Why?

On modern macOS (Apple Silicon), plugging in a Logitech G27 starts it in legacy compatibility mode (`046D:C294`). macOS's `IOUserUSBHostHIDDevice` / `gamecontrollerd` fails to read Endpoint `0x81` (`0xe00002ed transaction error`), causing an endless ~370 ms disconnect/reconnect loop.

**WheelUnlock** listens for Logitech USB devices via IOKit (`IOUSBHostDevice`) and sends the native Logitech G27 mode-switch sequence (`0xF8 0x0A` + `0xF8 0x09 0x04 0x01`) directly over **USB Control Endpoint 0** (`SET_REPORT`), bypassing the HID driver completely.

## Features

- **Instant Auto-Unlock**: Event-driven IOKit hotplug detection switches `0xC294 → 0xC29B` immediately on plug-in.
- **Rotation Range Selector**: Quickly set operating range (`200°`, `360°`, `540°`, `720°`, `900°`).
- **Live Input Tester**: Real-time steering angle, pedals (clutch/brake/gas), H-shifter gear (`1–6`, `R`), D-pad, and all 23 buttons — active only while open.
- **Zero Dependencies**: Pure Swift + IOKit (no Homebrew, no `libusb`, no kernel extensions).
- **Launch at Login**: Native `SMAppService` support.

## Tested Games

- **Euro Truck Simulator 2** (Native macOS via Rosetta 2)

## Requirements

- macOS 26.0+ (Apple Silicon / Intel)
- Xcode 26+ (to build from source)
- Logitech G27 Racing Wheel

## Build from Source

1. Clone the repository and open `WheelUnlock.xcodeproj` in Xcode.
2. Select the `WheelUnlock` scheme (My Mac) and press **Run (`⌘R`)**.

## License

MIT — see [LICENSE](LICENSE).
