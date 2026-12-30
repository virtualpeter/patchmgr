import AppKit
import SwiftUI

enum PatchMgrWindowID {
    static let updates = "updates"
}

extension Notification.Name {
    static let patchMgrOpenUpdates = Notification.Name("virtualpete.patchmgr.openUpdates")
}

@MainActor
final class PatchMgrWindowRouter {
    static let shared = PatchMgrWindowRouter()
    var openUpdates: (() -> Void)?

    func showUpdates() {
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        openUpdates?()
        NSApp.windows.first { $0.title == "PatchMgr" }?.makeKeyAndOrderFront(nil)
    }
}

final class PatchMgrAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in
            PatchMgrWindowRouter.shared.showUpdates()
        }
        NotificationCenter.default.post(name: .patchMgrOpenUpdates, object: nil)
        return true
    }
}

@main
struct PatchMgrApp: App {
    @NSApplicationDelegateAdaptor(PatchMgrAppDelegate.self) private var appDelegate
    @State private var model = UpdatesViewModel()

    var body: some Scene {
        Window("PatchMgr", id: PatchMgrWindowID.updates) {
            ContentView(model: model)
        }
        .defaultSize(width: 560, height: 480)
        MenuBarExtra {
            MenuBarContent()
        } label: {
            MenuBarLabel()
        }
    }
}

private struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: "shippingbox")
            .onAppear(perform: registerOpenWindow)
            .onReceive(NotificationCenter.default.publisher(for: .patchMgrOpenUpdates)) { _ in
                PatchMgrWindowRouter.shared.showUpdates()
            }
    }

    private func registerOpenWindow() {
        PatchMgrWindowRouter.shared.openUpdates = {
            openWindow(id: PatchMgrWindowID.updates)
        }
    }
}

private struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Pending Updates") {
            PatchMgrWindowRouter.shared.openUpdates = {
                openWindow(id: PatchMgrWindowID.updates)
            }
            PatchMgrWindowRouter.shared.showUpdates()
        }
        Divider()
        Button("Quit") {
            NSApp.terminate(nil)
        }
    }
}
