import SwiftUI

@main
struct WheelUnlockApp: App {
    @State private var controller = WheelController()

    var body: some Scene {
        MenuBarExtra {
            ContentView(controller: controller)
        } label: {
            Image(systemName: controller.state.symbolName)
        }
        .menuBarExtraStyle(.window)
    }
}
