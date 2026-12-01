import SwiftUI

struct ContentView: View {
    @Bindable var controller: WheelController

    @State private var inputMonitor = WheelInputMonitor()
    @State private var showTester = false
    @Namespace private var rangeNamespace

    private var statusTint: Color {
        switch controller.state {
        case .disconnected: .secondary
        case .unlocking: .orange
        case .connected: .green
        case .error: .red
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            headerCard
            rotationCard
            if showTester {
                inputTesterCard
            }
            settingsCard
            footerBar
        }
        .padding(16)
        .frame(width: 348)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.snappy(duration: 0.25), value: controller.state)
        .animation(.snappy(duration: 0.25), value: showTester)
        .onChange(of: showTester) { _, open in
            syncInputMonitor(open: open)
        }
        .onChange(of: controller.state) { _, _ in
            syncInputMonitor(open: showTester)
        }
        .onAppear {
            syncInputMonitor(open: showTester)
        }
        .onDisappear {
            inputMonitor.stop()
        }
    }

    private func syncInputMonitor(open: Bool) {
        if open, case .connected(_, let pid) = controller.state {
            inputMonitor.start(pid: pid)
        } else {
            inputMonitor.stop()
        }
    }

    // MARK: - Header Status Card

    private var headerCard: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: controller.state.symbolName)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(statusTint)
                    .symbolEffect(.pulse, isActive: controller.state == .unlocking)

                if controller.state.isConnected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white, .green)
                        .offset(x: 4, y: 4)
                }
            }
            .frame(width: 48, height: 48)
            .glassEffect(.regular.tint(statusTint.opacity(0.22)), in: .circle)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(controller.state.title)
                        .font(.headline)
                        .lineLimit(1)

                    if controller.state.isConnected {
                        Circle()
                            .fill(.green)
                            .frame(width: 7, height: 7)
                    }
                }

                Text(controller.state.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    // MARK: - Rotation Range Selector

    private var rotationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Rotation Range", systemImage: "dial.medium")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(controller.rotationDegrees)°")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(controller.state.isConnected ? .primary : .secondary)
            }

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(WheelController.rotationPresets, id: \.self) { deg in
                        let selected = controller.rotationDegrees == deg
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                controller.applyRotation(deg)
                            }
                        } label: {
                            Text("\(deg)°")
                                .font(.caption.monospacedDigit().weight(selected ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(selected ? .white : .primary)
                        .glassEffect(
                            selected
                                ? .regular.tint(.accentColor).interactive()
                                : .regular.interactive(),
                            in: .capsule
                        )
                        .glassEffectID(deg, in: rangeNamespace)
                    }
                }
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    // MARK: - Live Input Tester Card

    private var inputTesterCard: some View {
        let angleDeg = inputMonitor.steering * (Double(controller.rotationDegrees) / 2.0)

        return VStack(spacing: 12) {
            HStack(spacing: 14) {
                // Live rotating steering wheel
                ZStack {
                    Image(systemName: "steeringwheel")
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(controller.state.isConnected ? .primary : .tertiary)

                    Circle()
                        .fill(.red)
                        .frame(width: 5, height: 5)
                        .offset(y: -18)
                }
                .rotationEffect(.degrees(angleDeg))
                .frame(width: 62, height: 62)
                .glassEffect(.regular, in: .circle)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Steering")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%+.0f°", angleDeg))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }

                    // Center-out steering bar
                    GeometryReader { geo in
                        let w = geo.size.width
                        let mid = w / 2
                        let offset = CGFloat(inputMonitor.steering) * mid
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary)
                            Rectangle()
                                .fill(.secondary.opacity(0.4))
                                .frame(width: 1)
                                .offset(x: mid)
                            Capsule()
                                .fill(.tint)
                                .frame(width: max(4, abs(offset)))
                                .offset(x: offset >= 0 ? mid : mid + offset)
                        }
                    }
                    .frame(height: 6)

                    HStack(spacing: 8) {
                        Label("Gear: \(inputMonitor.currentGear)", systemImage: "gearshift.layout.sixspeed")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(inputMonitor.currentGear == "N" ? .secondary : .primary)
                        Spacer()
                        Text("D-Pad \(inputMonitor.dpadLabel)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(inputMonitor.dpad == nil ? .secondary : .primary)
                    }
                }
            }

            // Live Pedals (Clutch / Brake / Gas)
            HStack(spacing: 8) {
                pedalBar(label: "Clutch", value: inputMonitor.clutch, color: .blue)
                pedalBar(label: "Brake", value: inputMonitor.brake, color: .red)
                pedalBar(label: "Gas", value: inputMonitor.gas, color: .green)
            }

            // 23 Live Button Indicators (1...23)
            let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 8)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(1...23, id: \.self) { num in
                    let active = inputMonitor.pressedButtons.contains(num)
                    Text("\(num)")
                        .font(.system(size: 10, weight: active ? .bold : .regular, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .foregroundStyle(active ? .white : .secondary)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary.opacity(0.6)))
                        )
                }
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    private func pedalBar(label: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int((value * 100).rounded()))%")
                    .font(.caption2.monospacedDigit().weight(.medium))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill(color.gradient)
                        .frame(width: max(0, geo.size.width * min(1, max(0, value))))
                }
            }
            .frame(height: 6)
        }
    }

    // MARK: - Settings

    private var settingsCard: some View {
        VStack(spacing: 10) {
            Toggle(isOn: $controller.autoUnlock) {
                Label("Auto-Unlock on Plug-in", systemImage: "bolt.fill")
                    .font(.subheadline)
            }
            .toggleStyle(.switch)

            Divider()
                .opacity(0.4)

            Toggle(isOn: Binding(
                get: { controller.launchAtLogin },
                set: { controller.toggleLaunchAtLogin($0) }
            )) {
                Label("Launch at Login", systemImage: "arrow.up.right.square")
                    .font(.subheadline)
            }
            .toggleStyle(.switch)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    // MARK: - Bottom Action Bar

    private var footerBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    controller.manualUnlock()
                } label: {
                    Label(
                        controller.state.isConnected ? "Rescan" : "Unlock Now",
                        systemImage: controller.state.isConnected ? "arrow.clockwise" : "lock.open.fill"
                    )
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.regular)

                Button {
                    showTester.toggle()
                } label: {
                    Image(systemName: showTester ? "gamecontroller.fill" : "gamecontroller")
                }
                .buttonStyle(.glass)
                .help("Test Wheel, Pedals & Buttons")

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(.glass)
                .help("Quit WheelUnlock")
            }
        }
    }
}

#Preview {
    ContentView(controller: WheelController())
        .background(.windowBackground)
}
