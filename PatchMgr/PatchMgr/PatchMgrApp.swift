import AppKit
import SwiftUI

@main
struct PatchMgrApp: App {
    @State private var model = UpdatesViewModel()

    var body: some Scene {
        WindowGroup("PatchMgr") {
            ContentView(model: model)
        }
        .defaultSize(width: 560, height: 480)
        MenuBarExtra("PatchMgr", systemImage: "shippingbox") {
            Button("Open Pending Updates") {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.windows.first?.makeKeyAndOrderFront(nil)
            }
            Divider()
            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
    }
}
