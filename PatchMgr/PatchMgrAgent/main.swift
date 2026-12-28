import AppKit
import Foundation
import PatchMgrKit
import UserNotifications
import os

final class AgentRuntime: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let logger = Logger(subsystem: PatchMgrConstants.logSubsystem, category: "agent")
    private let client: DaemonClient
    private var lastNotificationCount = 0
    private var lastNotifiedAt: Date?

    override init() {
        #if DEBUG
        client = DaemonClient(allowIdentifierOnly: true)
        #else
        client = DaemonClient(allowIdentifierOnly: false)
        #endif
        super.init()
    }

    func start() {
        UNUserNotificationCenter.current().delegate = self
        registerCategories()
        requestNotificationPermission()
        client.onCatalogChange = { [weak self] in
            Task { await self?.refreshAndNotify(force: true) }
        }
        connectWithRetry()
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { await self?.refreshAndNotify(force: false) }
        }
        RunLoop.main.run()
    }

    private func connectWithRetry() {
        do {
            try client.connect()
            Task { await refreshAndNotify(force: true) }
        } catch {
            logger.error("Agent could not reach daemon: \(error.localizedDescription, privacy: .public)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                self?.connectWithRetry()
            }
        }
    }

    private func registerCategories() {
        let review = UNNotificationAction(identifier: "REVIEW", title: "Review", options: [.foreground])
        let later = UNNotificationAction(identifier: "LATER", title: "Later", options: [])
        let category = UNNotificationCategory(
            identifier: "PATCHMGR_PENDING",
            actions: [review, later],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                self.logger.error("Notification permission failed: \(error.localizedDescription, privacy: .public)")
            } else {
                self.logger.info("Notification permission granted=\(granted)")
            }
        }
    }

    @MainActor
    private func refreshAndNotify(force: Bool) async {
        do {
            let snapshot = try await client.fetchSnapshot()
            let count = snapshot.updates.count
            guard count > 0, snapshot.inboxHealthy else {
                lastNotificationCount = 0
                return
            }
            if !force, count == lastNotificationCount { return }
            lastNotificationCount = count
            lastNotifiedAt = Date()
            postNotification(count: count)
        } catch {
            logger.error("Agent refresh failed: \(error.localizedDescription, privacy: .public)")
            try? client.connect()
        }
    }

    private func postNotification(count: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Updates ready"
        content.body = count == 1 ? "1 update is ready to review." : "\(count) updates are ready to review."
        content.sound = .default
        content.interruptionLevel = .active
        content.categoryIdentifier = "PATCHMGR_PENDING"
        let request = UNNotificationRequest(identifier: "patchmgr.pending", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        switch response.actionIdentifier {
        case "LATER":
            await deferPendingUpdates()
        default:
            openApp()
        }
    }

    private func deferPendingUpdates() async {
        do {
            let snapshot = try await client.fetchSnapshot()
            let ids = snapshot.updates.map(\.id)
            guard !ids.isEmpty else { return }
            _ = try await client.deferUpdates(ids)
        } catch {
            logger.error("Later deferral failed: \(error.localizedDescription, privacy: .public)")
            openApp()
        }
    }

    private func openApp() {
        let url = URL(fileURLWithPath: "/Applications/PatchMgr.app")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}

let agent = AgentRuntime()
agent.start()
